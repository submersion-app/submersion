import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/localized_bearing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_profile_chart.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A lake [scene] with the result of a measurement below it. The scene keeps
/// its state when one starts or ends, and at least a good part of the height.
class LakeMeasureFrame extends StatelessWidget {
  const LakeMeasureFrame({super.key, required this.tools, required this.scene});

  final LakeSceneTools tools;
  final Widget scene;

  static const double _panelShare = 0.6;

  /// Less height than this has no room for the cross-section to begin with.
  static const double _lowView = 420;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        Expanded(child: scene),
        LakeMeasurePanel(
          tools: tools,
          startsFolded: constraints.maxHeight < _lowView,
          maxHeight: constraints.maxHeight * _panelShare,
        ),
      ],
    ),
  );
}

/// The result of the measurement under way in [tools] (issue #6221): the
/// distances, the greatest depth, the headings and the cross-section, which
/// folds away.
/// Nothing while no one measures.
class LakeMeasurePanel extends ConsumerStatefulWidget {
  const LakeMeasurePanel({
    super.key,
    required this.tools,
    required this.startsFolded,
    this.maxHeight = double.infinity,
  });

  final LakeSceneTools tools;

  /// Whether the cross-section starts folded: where the scene is small
  /// already.
  final bool startsFolded;

  /// What does not fit into this scrolls.
  final double maxHeight;

  @override
  ConsumerState<LakeMeasurePanel> createState() => _LakeMeasurePanelState();
}

class _LakeMeasurePanelState extends ConsumerState<LakeMeasurePanel> {
  /// Null until the diver folds or unfolds it.
  bool? _open;

  LakeSceneTools get _tools => widget.tools;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_tools.measure, _tools.profile]),
    builder: (context, _) {
      final measure = _tools.measure.value;
      return measure == null
          ? const SizedBox.shrink()
          : _panel(context, measure, _tools.profile.value);
    },
  );

  Widget _panel(
    BuildContext context,
    LakeMeasure measure,
    LakeProfile profile,
  ) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final theme = Theme.of(context);
    final points = measure.points.length;
    // Until a view has read the terrain there is nothing to show.
    final measured = points > 1 && profile.stops.length == points;
    final open = _open ?? !widget.startsFolded;
    // Worked out from every sample: once, for the header and the details.
    final bedSections = profile.bedSections;
    final bed = LakeProfile.sumOf(bedSections);
    final deepest = profile.greatestDepth;
    return Material(
      key: const ValueKey('lakeMeasurePanel'),
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        bottom: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  texts: [
                    Text(
                      measured
                          ? l10n.lakeMap_measure_level(
                              units.formatGeoDistance(
                                profile.length,
                                decimals: 2,
                              ),
                            )
                          : points == 0
                          ? l10n.lakeMap_measure_first
                          : l10n.lakeMap_measure_next,
                      style: measured
                          ? theme.textTheme.titleMedium
                          : theme.textTheme.bodyMedium,
                    ),
                    // The depth belongs here rather than in the line that
                    // scrolls: the cross-section labels its lower edge, which
                    // is deeper than a shallow line goes.
                    if (measured)
                      Wrap(
                        spacing: Spacing.s16,
                        children: [
                          if (bed != null)
                            Text(
                              l10n.lakeMap_measure_bed(
                                units.formatGeoDistance(bed, decimals: 2),
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                          if (deepest != null)
                            Text(
                              l10n.lakeMap_measure_deepest(
                                units.formatDepth(deepest),
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                  ],
                  buttons: [
                    if (measured)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          open ? Icons.expand_more : Icons.expand_less,
                        ),
                        tooltip: open
                            ? l10n.lakeMap_measure_hideSection
                            : l10n.lakeMap_measure_showSection,
                        onPressed: () => setState(() => _open = !open),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.undo),
                      tooltip: l10n.lakeMap_measure_undo,
                      onPressed: points == 0
                          ? null
                          : () => _tools.editMeasure((m) => m.removeLast()),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline),
                      tooltip: l10n.lakeMap_measure_clear,
                      onPressed: points == 0
                          ? null
                          : () => _tools.editMeasure(
                              (_) => const LakeMeasure([]),
                            ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.s8,
                        ),
                      ),
                      onPressed: _tools.stopMeasuring,
                      child: Text(l10n.common_action_done),
                    ),
                  ],
                ),
                if (measured)
                  _Details(
                    profile: profile,
                    bedSections: bedSections,
                    headings: measure.headings,
                    units: units,
                  ),
                if (measured && open) ...[
                  LakeProfileChart(
                    profile: profile,
                    cursor: _tools.cursor,
                    onRemovePoint: (i) =>
                        _tools.editMeasure((m) => m.removeAt(i)),
                  ),
                  const SizedBox(height: Spacing.s4),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The result with the buttons beside it, or below it where that leaves the
/// texts too little: with large text on a phone.
class _Header extends StatelessWidget {
  const _Header({required this.texts, required this.buttons});

  final List<Widget> texts;
  final List<Widget> buttons;

  static const double _buttonWidth = 48;

  /// The least width for the texts, at the usual text size.
  static const double _textWidth = 130;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: texts,
    );
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final beside =
            constraints.maxWidth - scaler.scale(_buttonWidth) * buttons.length;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
          child: beside >= scaler.scale(_textWidth)
              ? Row(
                  children: [
                    Expanded(child: text),
                    ...buttons,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text,
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: buttons,
                    ),
                  ],
                ),
        );
      },
    );
  }
}

/// What the cross-section does not say: where each section heads and, for more
/// than one, how long each is along the bottom. In one line that scrolls: a
/// long measurement must not push the terrain off the screen.
class _Details extends StatelessWidget {
  const _Details({
    required this.profile,
    required this.bedSections,
    required this.headings,
    required this.units,
  });

  final LakeProfile profile;

  /// How long each section of [profile] is along the bottom.
  final List<double?> bedSections;

  /// Where each section heads, degrees from true north.
  final List<double?> headings;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final sections = profile.sections;
    final l10n = context.l10n;
    final texts = [
      if (headings case [final only?])
        l10n.lakeMap_measure_heading(localizedBearing(l10n, only)),
      // Said once for all the sections after it.
      if (headings.length > 1 && headings.nonNulls.isNotEmpty)
        l10n.lakeMap_measure_headingsTrueNorth,
      if (sections.length > 1)
        for (final (i, meters) in sections.indexed)
          _section(context, i, meters, bedSections[i]),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final text in texts)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: Spacing.s16),
                child: Text(text, style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }

  String _section(BuildContext context, int i, double level, double? bed) {
    final l10n = context.l10n;
    final distance = units.formatGeoDistance(level, decimals: 2);
    final length = bed == null
        ? distance
        : l10n.lakeMap_measure_sectionBed(
            distance,
            units.formatGeoDistance(bed, decimals: 2),
          );
    final parts = [
      if (headings[i] case final heading?) localizedBearing(l10n, heading),
      length,
    ];
    return '${i + 1}–${i + 2}: ${parts.join(' · ')}';
  }
}
