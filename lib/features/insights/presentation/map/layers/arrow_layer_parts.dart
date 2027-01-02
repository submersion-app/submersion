import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/arrow_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_arrow_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_mark_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Which way an arrow points. Current and wind are named by opposite
/// conventions, so this is always in the legend and at the switch.
String _pointsText(AppLocalizations l10n, ArrowLayerKind kind) =>
    switch (kind) {
      ArrowLayerKind.current => l10n.insights_map_current_legendPoints,
      ArrowLayerKind.wind => l10n.insights_map_wind_legendPoints,
    };

/// What the layer counted and could not draw; "None in this view" with no
/// dive in the view at all.
List<String> _leftOut(
  AppLocalizations l10n,
  ArrowLayerKind kind,
  MapArrows data,
) {
  final silent = data.notRecorded;
  final off = data.offMap.recorded;
  final notes = switch (kind) {
    ArrowLayerKind.current => [
      if (silent > 0) l10n.insights_map_current_legendNotRecorded(silent),
      if (off > 0) l10n.insights_map_current_legendOffMap(off),
    ],
    ArrowLayerKind.wind => [
      if (silent > 0) l10n.insights_map_wind_legendNotRecorded(silent),
      if (off > 0) l10n.insights_map_wind_legendOffMap(off),
    ],
  };
  return notes.isEmpty && !data.drawsAny
      ? [l10n.insights_map_legend_none]
      : notes;
}

/// The notes under the layer's switch: which way an arrow points, and while
/// the layer draws nothing, why.
class ArrowLayerNotes extends ConsumerWidget {
  const ArrowLayerNotes({super.key, required this.kind});

  final ArrowLayerKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return mapOptionNotes(
      context,
      key: ValueKey('insights_map_${kind.layerId}Notes'),
      notes: [
        _pointsText(l10n, kind),
        ...siteMarkNotes(
          l10n,
          ref.watch(kind.shown),
          whyEmpty: (data) =>
              data.drawsAny ? const [] : _leftOut(l10n, kind, data),
        ),
      ],
    );
  }
}

class ArrowLayerLegend extends ConsumerWidget {
  const ArrowLayerLegend({super.key, required this.kind});

  final ArrowLayerKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final title = kind.title(l10n);
    return MapLegendBlock.async<MapArrows>(
      title: title,
      value: ref.watch(kind.shown),
      // Never only "None in this view": which way an arrow points is said
      // whenever the layer is on.
      isEmpty: (_) => false,
      onRetry: () => ref.invalidate(kind.source),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          (_ArrowSwatch(kind: kind, step: 1), _pointsText(l10n, kind)),
          if (data.drawsAny) ...[
            for (final (step, text) in _steps(l10n, units).indexed)
              (_ArrowSwatch(kind: kind, step: step), text),
            (
              _ArrowSwatch(kind: kind, step: null),
              l10n.insights_map_arrows_legendNoSingle,
            ),
          ],
        ],
        notes: [
          if (data.drawsAny) l10n.insights_map_arrows_legendUpToTwo,
          ..._leftOut(l10n, kind, data),
        ],
      ),
    );
  }

  List<String> _steps(AppLocalizations l10n, UnitFormatter units) {
    switch (kind) {
      case ArrowLayerKind.current:
        return [
          CurrentStrength.light.localizedName(l10n),
          CurrentStrength.moderate.localizedName(l10n),
          CurrentStrength.strong.localizedName(l10n),
        ];
      case ArrowLayerKind.wind:
        final [low, high] = [
          for (final bound in kWindStepBounds) units.formatWindSpeed(bound),
        ];
        return [
          l10n.insights_map_wind_stepBelow(low),
          l10n.insights_map_wind_stepBetween(low, high),
          l10n.insights_map_wind_stepFrom(high),
        ];
    }
  }
}

/// An arrow at thickness [step] as the map draws it, or the round mark when
/// [step] is null.
class _ArrowSwatch extends StatelessWidget {
  const _ArrowSwatch({required this.kind, required this.step});

  final ArrowLayerKind kind;
  final int? step;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(24, 14),
    painter: _ArrowSwatchPainter(kind, step),
  );
}

class _ArrowSwatchPainter extends CustomPainter {
  const _ArrowSwatchPainter(this.kind, this.step);

  final ArrowLayerKind kind;
  final int? step;

  static const double _length = 20;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    if (step case final step?) {
      canvas
        ..save()
        ..translate(centre.dx - _length / 2, centre.dy);
      paintSiteArrow(
        canvas,
        style: kind.style,
        step: step,
        color: kind.color,
        length: _length,
      );
      canvas.restore();
    } else {
      paintSiteRoundMark(canvas, centre, color: kind.color);
    }
  }

  @override
  bool shouldRepaint(_ArrowSwatchPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.step != step;
}

/// The card of a site's current or wind: every heading with its dives, and
/// the readings that have none.
class ArrowLayerCard extends ConsumerWidget {
  const ArrowLayerCard({super.key, required this.kind, required this.siteIds});

  final ArrowLayerKind kind;
  final List<String> siteIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    return SiteMarkCard<MapArrows, MapArrowTally>(
      siteIds: siteIds,
      chart: kind.title(l10n),
      data: ref.watch(kind.shown),
      siteOf: (data, siteId) => data.bySite[siteId],
      draws: (sites) => sites.any((tally) => tally.drawsMark),
      content: (data, sites) {
        final tally = MapArrowTally.combine(sites);
        final style = Theme.of(context).textTheme.bodyMedium;
        return (
          facts: [
            switch (kind) {
              ArrowLayerKind.current => l10n.insights_map_current_cardRecorded(
                tally.recorded,
                tally.dives,
              ),
              ArrowLayerKind.wind => l10n.insights_map_wind_cardRecorded(
                tally.recorded,
                tally.dives,
              ),
            },
          ],
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, value) in _rows(l10n, units, tally))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
                  child: Text(
                    l10n.insights_map_card_labelValue(label, value),
                    style: style,
                  ),
                ),
            ],
          ),
        );
      },
      load: (ids) =>
          (repository, diverId, scope) => switch (kind) {
            ArrowLayerKind.current => repository.getMapCurrentDiveIds(
              siteIds: ids,
              diverId: diverId,
              filter: scope,
            ),
            ArrowLayerKind.wind => repository.getMapWindDiveIds(
              siteIds: ids,
              diverId: diverId,
              filter: scope,
            ),
          },
    );
  }

  List<(String label, String value)> _rows(
    AppLocalizations l10n,
    UnitFormatter units,
    MapArrowTally tally,
  ) {
    String dives(int count) => l10n.insights_map_card_dives(count);
    final (none, magnitudeOnly) = switch (kind) {
      ArrowLayerKind.current => (
        CurrentDirection.none.localizedName(l10n),
        l10n.insights_map_current_strengthOnly,
      ),
      ArrowLayerKind.wind => (
        l10n.insights_map_wind_calm,
        l10n.insights_map_wind_speedOnly,
      ),
    };
    return [
      for (final point in rankedHeadings(tally))
        (
          point.localizedName(l10n),
          _headingText(l10n, units, tally.headings[point]!),
        ),
      if (tally.none > 0) (none, dives(tally.none)),
      if (tally.variable > 0)
        (CurrentDirection.variable.localizedName(l10n), dives(tally.variable)),
      if (tally.magnitudeOnly > 0) (magnitudeOnly, dives(tally.magnitudeOnly)),
    ];
  }

  String _headingText(
    AppLocalizations l10n,
    UnitFormatter units,
    MapHeadingTally heading,
  ) {
    final dives = l10n.insights_map_card_dives(heading.dives);
    final text = switch (kind) {
      ArrowLayerKind.current => switch (typicalStrength(heading)) {
        null || CurrentStrength.none =>
          l10n.insights_map_current_cardStrengthUnknown(dives),
        CurrentStrength.light => l10n.insights_map_current_cardMostlyLight(
          dives,
        ),
        CurrentStrength.moderate =>
          l10n.insights_map_current_cardMostlyModerate(dives),
        CurrentStrength.strong => l10n.insights_map_current_cardMostlyStrong(
          dives,
        ),
      },
      ArrowLayerKind.wind => switch (meanSpeed(heading)) {
        null => l10n.insights_map_wind_cardSpeedUnknown(dives),
        final mean => l10n.insights_map_wind_cardAverage(
          dives,
          units.formatWindSpeed(mean),
        ),
      },
    };
    // "Mostly strong" from one dive in ten would be more than the log
    // knows, so a card says how many dives it rests on.
    final measured = switch (kind) {
      ArrowLayerKind.current => heading.strengthDives,
      ArrowLayerKind.wind => heading.speedDives,
    };
    if (measured == 0 || measured == heading.dives) return text;
    return switch (kind) {
      ArrowLayerKind.current => l10n.insights_map_current_cardStrengthPartial(
        text,
        measured,
      ),
      ArrowLayerKind.wind => l10n.insights_map_wind_cardSpeedPartial(
        text,
        measured,
      ),
    };
  }
}
