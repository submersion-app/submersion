import 'package:flutter/material.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_profile_batcher.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_geometry.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_painter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The plot's height, in logical pixels.
const double kSiteOverlayPlotHeight = 180;

/// Every dive at a site on one depth-over-time chart (issue #5365): faint
/// lines that build into a band where dives agree, and one dive highlighted
/// over them with a label that opens it.
///
/// Draws the Dives list's downsampled profiles from
/// [batchProfileCacheProvider], asking [diveProfileBatcherProvider] for the
/// ones it lacks, and the highlighted dive at full resolution from
/// [diveProfileProvider]. A dive with no samples is never drawn: an
/// estimated outline here would read as a recorded dive. With nothing to
/// draw the overlay takes no space.
class SiteProfileOverlay extends ConsumerStatefulWidget {
  const SiteProfileOverlay({
    super.key,
    required this.candidates,
    required this.eligibleCount,
    required this.highlightedDiveId,
    required this.onHighlight,
    required this.onOpen,
  });

  /// The dives the overlay may draw, newest first (see `overlayCandidates`).
  final List<DiveSummary> candidates;

  /// How many dives at the site the overlay could draw in all, for the
  /// "Newest 200 of N" note.
  final int eligibleCount;

  /// The dive to highlight; the newest drawn dive when null or not drawn.
  final String? highlightedDiveId;

  final ValueChanged<String> onHighlight;
  final ValueChanged<String> onOpen;

  @override
  ConsumerState<SiteProfileOverlay> createState() => _SiteProfileOverlayState();
}

class _SiteProfileOverlayState extends ConsumerState<SiteProfileOverlay> {
  Map<String, List<DiveProfilePoint>> _lines = const {};
  SiteProfileOverlayGeometry _bandGeometry = SiteProfileOverlayGeometry.of(
    const {},
  );

  /// The band stretched to a highlighted line that reaches past it, and the
  /// line it was stretched to.
  SiteProfileOverlayGeometry? _fitted;
  List<DiveProfilePoint>? _fittedTo;

  List<String> get _ids => [for (final s in widget.candidates) s.id];

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(SiteProfileOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = [for (final s in oldWidget.candidates) s.id];
    if (!_sameIds(oldIds, _ids)) _scheduleLoad();
  }

  static bool _sameIds(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _scheduleLoad() {
    final ids = _ids;
    if (ids.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(diveProfileBatcherProvider).load(ids);
    });
  }

  /// The band's own geometry, reused while every line is the same list so
  /// the band repaints only when what it draws changes; stretched to [fit]
  /// only while the highlighted line reaches past it.
  SiteProfileOverlayGeometry _geometryFor(
    Map<String, List<DiveProfilePoint>> lines,
    List<DiveProfilePoint> fit,
  ) {
    final same =
        lines.length == _lines.length &&
        lines.entries.every((e) => identical(_lines[e.key], e.value));
    if (!same) {
      _lines = lines;
      _bandGeometry = SiteProfileOverlayGeometry.of(lines);
      _fitted = null;
    }
    final band = _bandGeometry;
    if (_withinAxes(fit, band)) return band;
    if (_fitted == null || !identical(_fittedTo, fit)) {
      _fittedTo = fit;
      _fitted = SiteProfileOverlayGeometry.of(lines, fit: fit);
    }
    return _fitted!;
  }

  static bool _withinAxes(
    List<DiveProfilePoint> line,
    SiteProfileOverlayGeometry geometry,
  ) => line.every(
    (p) => p.timestamp <= geometry.maxSeconds && p.depth <= geometry.maxDepth,
  );

  @override
  Widget build(BuildContext context) {
    final cache = ref.watch(batchProfileCacheProvider);
    final lines = {
      for (final s in widget.candidates)
        if (cache[s.id]?.isNotEmpty ?? false) s.id: cache[s.id]!,
    };
    if (lines.isEmpty) return const SizedBox.shrink();

    final drawn = widget.candidates
        .where((s) => lines.containsKey(s.id))
        .toList(growable: false);
    final highlighted = drawn.firstWhere(
      (s) => s.id == widget.highlightedDiveId,
      orElse: () => drawn.first,
    );
    final fullLine = ref.watch(diveProfileProvider(highlighted.id)).value;
    final highlightLine = (fullLine?.isNotEmpty ?? false)
        ? fullLine!
        : lines[highlighted.id]!;
    final geometry = _geometryFor(lines, highlightLine);

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final units = ref.watch(unitFormatterProvider);
    final axisStyle = theme.textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    // The candidates were capped, so the site has dives this chart leaves
    // out. Decided from the candidates, not the lines: a capped candidate
    // without samples draws nothing but is still one of the newest.
    final showNote =
        widget.candidates.length >= kSiteOverlayMaxDives &&
        widget.eligibleCount > widget.candidates.length;

    // The plot paints time left to right in every language, so its labels
    // are laid out left to right too, or a right-to-left locale would put
    // the end time under the entry and the depths beside the surfacing.
    // The label is read in the app's own direction, not the plot's.
    final readingDirection = Directionality.of(context);
    final axes = Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: context.l10n.diveSites_detail_overlay_semantics(
              drawn.length,
            ),
            textDirection: readingDirection,
            child: Row(
              children: [
                SizedBox(
                  height: kSiteOverlayPlotHeight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        units.formatDepth(0, decimals: 0),
                        key: const ValueKey('siteProfileOverlayDepthTop'),
                        style: axisStyle,
                      ),
                      Text(
                        units.formatDepth(geometry.maxDepth, decimals: 0),
                        style: axisStyle,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Spacing.s8),
                Expanded(
                  child: _Plot(
                    key: const ValueKey('siteProfileOverlayPlot'),
                    geometry: geometry,
                    highlightLine: highlightLine,
                    bandColor: colorScheme.onSurfaceVariant,
                    highlightColor: colorScheme.primary,
                    onTapDive: widget.onHighlight,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Spacing.s4),
          // The time axis's end only: its start is the entry at the top
          // left. The runtime formatter reads under a minute as no value,
          // so a site of sub-minute dives shows no end time either.
          if (geometry.maxSeconds >= Duration.secondsPerMinute)
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                DiveField.runtime.formatValue(
                  Duration(seconds: geometry.maxSeconds),
                  units,
                ),
                key: const ValueKey('siteProfileOverlayTimeEnd'),
                style: axisStyle,
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        axes,
        const SizedBox(height: Spacing.s8),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // A button rather than a chip: a chip draws its label on one
            // line and fades the rest, losing the depth and time on a
            // narrow phone or with large text.
            OutlinedButton.icon(
              key: const ValueKey('siteProfileOverlayLabel'),
              icon: const Icon(Icons.show_chart),
              label: Text(_labelFor(highlighted, units)),
              onPressed: () => widget.onOpen(highlighted.id),
            ),
            if (showNote)
              Text(
                context.l10n.diveSites_detail_overlay_newestOf(
                  drawn.length,
                  widget.eligibleCount,
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }

  static String _labelFor(DiveSummary dive, UnitFormatter units) => [
    if (dive.diveNumber != null) '#${dive.diveNumber}',
    units.formatDate(dive.entryTime ?? dive.dateTime),
    if (dive.maxDepth != null) units.formatDepth(dive.maxDepth),
    if (dive.runtime != null)
      DiveField.runtime.formatValue(dive.runtime, units),
  ].join(' · ');
}

/// The band, the highlight over it, and taps that pick a line.
class _Plot extends StatelessWidget {
  const _Plot({
    super.key,
    required this.geometry,
    required this.highlightLine,
    required this.bandColor,
    required this.highlightColor,
    required this.onTapDive,
  });

  final SiteProfileOverlayGeometry geometry;
  final List<DiveProfilePoint> highlightLine;
  final Color bandColor;
  final Color highlightColor;
  final ValueChanged<String> onTapDive;

  @override
  Widget build(BuildContext context) {
    // Inset inside the clip, so a line along an edge (a surface interval,
    // the deepest dive's bottom, the longest dive's end) draws its whole
    // stroke rather than half of it.
    return SizedBox(
      height: kSiteOverlayPlotHeight,
      child: ClipRect(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s2),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) {
                  final id = geometry.nearestDiveId(
                    details.localPosition,
                    size,
                  );
                  if (id != null) onTapDive(id);
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: SiteProfileBandPainter(
                          geometry: geometry,
                          color: bandColor,
                        ),
                      ),
                    ),
                    CustomPaint(
                      painter: SiteProfileHighlightPainter(
                        geometry: geometry,
                        line: highlightLine,
                        color: highlightColor,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
