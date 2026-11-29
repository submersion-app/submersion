import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/gradient_factor_source.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';
import 'package:submersion/features/dive_log/presentation/info/deco_status_info.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_card_title.dart';
import 'package:submersion/features/dive_log/presentation/widgets/deco_stop_reserve.dart';

/// The least height of the card's stop row for each width it has been laid
/// out at, kept per dive (its statuses list) and per look (unit, text scale,
/// labels and styles): the card rebuilds on every cursor move, and the
/// answer for a width does not change between moments.
final _reservedHeights = Expando<Map<String, Map<double, double>>>(
  'decoStopRowHeights',
);

/// A stop chip's and the gradient factor chip's padding, plus their 0.5
/// border on each side, which a [Container]'s decoration adds to its size.
const EdgeInsets _chipPadding = EdgeInsets.symmetric(
  horizontal: 6,
  vertical: 2,
);
const EdgeInsets _chipInset = EdgeInsets.symmetric(
  horizontal: 6.5,
  vertical: 2.5,
);

/// A stop chip's text, its depth in the diver's unit.
String _stopLabel(DecoStop stop, UnitFormatter units) =>
    '${stop.durationFormatted} @ ${units.formatDepth(stop.depthMeters, decimals: 0)}';

/// Compact card displaying decompression status metrics.
///
/// Shows the header (deco/no-deco badge), key metrics (NDL/Ceiling, TTS,
/// GF99, SurfGF), and a bottom row with the gradient factors and deco stops.
///
/// This is the "data" half of the original CompactDecoPanel, separated from
/// the tissue visualization which now lives in [CompactTissueLoadingCard].
class CompactDecoStatusCard extends ConsumerWidget {
  /// Current decompression status
  final DecoStatus status;

  /// Where the gradient factors on show came from (#1047).
  ///
  /// [status] carries the pair the engine ran with but not its provenance, and
  /// most dive computers report no gradient factors at all -- so an unlabelled
  /// chip reads as the computer's configuration when it is usually the diver's
  /// own setting. Null keeps the plain chip, for callers that have no dive in
  /// hand to attribute it to.
  final GradientFactorSource? gfSource;

  /// Optional time label (e.g. "at 3:42") shown next to the title on hover
  final String? subtitle;

  /// Every moment of the dive [status] is one of (issue #5217). The card
  /// keeps its stop row as tall as the tallest of their stop lists wraps at
  /// the card's width, so its height never changes as the cursor moves.
  ///
  /// [status] follows the profile cursor, so without this the card grew and
  /// shrank as its stop chips came and went, moving everything below it:
  /// the media thumbnails jumped under a finger or a pointer sweeping them.
  final List<DecoStatus> diveStatuses;

  const CompactDecoStatusCard({
    super.key,
    required this.status,
    this.gfSource,
    this.subtitle,
    this.diveStatuses = const [],
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeaderRow(context, colorScheme, textTheme),
            const SizedBox(height: 8),
            _buildMetricsRow(context, units, colorScheme, textTheme),
            const SizedBox(height: 6),
            _buildBottomRow(context, units, colorScheme, textTheme),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderRow(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(
            status.inDeco ? Icons.warning : Icons.check_circle,
            size: 16,
            color: status.inDeco ? Colors.orange : Colors.green,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: CompactCardTitle(
            title: context.l10n.diveLog_detail_section_decoStatus,
            cursorTime: subtitle,
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          label: status.inDeco
              ? context.l10n.diveLog_deco_semantics_required
              : context.l10n.diveLog_deco_semantics_notRequired,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: status.inDeco
                  ? Colors.orange.withValues(alpha: 0.2)
                  : Colors.green.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              status.inDeco
                  ? context.l10n.diveLog_deco_badge_deco
                  : context.l10n.diveLog_deco_badge_noDeco,
              style: textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: status.inDeco ? Colors.orange : Colors.green,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        HeaderInfoButton(
          title: context.l10n.diveLog_detail_section_decoStatus,
          height: 20,
          content: (context) => decoStatusInfo(
            context.l10n,
            infoUnits(context),
            inDeco: status.inDeco,
            hasStops: status.decoStops.isNotEmpty,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsRow(
    BuildContext context,
    UnitFormatter units,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Row(
      children: [
        // NDL or Ceiling
        Expanded(
          child: _buildCompactMetric(
            context,
            value: status.inDeco
                ? units.formatDepth(status.ceilingMeters)
                : status.ndlFormatted,
            label: status.inDeco
                ? context.l10n.diveLog_deco_label_ceiling
                : context.l10n.diveLog_deco_label_ndl,
            textTheme: textTheme,
            colorScheme: colorScheme,
          ),
        ),

        // TTS
        Expanded(
          child: _buildCompactMetric(
            context,
            value: status.ttsFormatted,
            label: context.l10n.diveLog_deco_label_tts,
            textTheme: textTheme,
            colorScheme: colorScheme,
          ),
        ),

        // GF99
        Expanded(
          child: _buildCompactMetric(
            context,
            value: '${status.gf99.toStringAsFixed(0)}%',
            label: context.l10n.diveLog_deco_label_gf99,
            textTheme: textTheme,
            colorScheme: colorScheme,
          ),
        ),

        // SurfGF
        Expanded(
          child: _buildCompactMetric(
            context,
            value: '${status.surfGf.toStringAsFixed(0)}%',
            label: context.l10n.diveLog_deco_label_surfGf,
            textTheme: textTheme,
            colorScheme: colorScheme,
          ),
        ),
      ],
    );
  }

  Widget _buildCompactMetric(
    BuildContext context, {
    required String value,
    required String label,
    required TextTheme textTheme,
    required ColorScheme colorScheme,
  }) {
    return Semantics(
      label: '$label: $value',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            // One line, as the value: NDL becomes Ceiling as the cursor
            // enters deco, and a label that wrapped at a large text size
            // changed the card's height (issue #5217).
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomRow(
    BuildContext context,
    UnitFormatter units,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    // Prefer the resolved source: it knows the origin, and its integers are
    // the ones the engine was configured with. Fall back to the per-sample
    // status for callers that pass no source.
    final low = gfSource?.low ?? (status.gfLow * 100).toInt();
    final high = gfSource?.high ?? (status.gfHigh * 100).toInt();
    final algorithm = gfSource != null && gfSource!.recordedNonGfAlgorithm
        ? _algorithmLabel(gfSource!.recordedAlgorithm!)
        : null;

    final String gfLabel;
    final String? gfTooltip;
    if (algorithm != null) {
      gfLabel = context.l10n.diveLog_deco_gf_chipRecordedAlgorithm(
        algorithm,
        low,
        high,
      );
      gfTooltip = context.l10n.diveLog_deco_gf_tooltipRecordedAlgorithm(
        algorithm,
      );
    } else if (gfSource?.isFromDiverSettings ?? false) {
      gfLabel = context.l10n.diveLog_deco_gf_chipFromSettings(low, high);
      gfTooltip = context.l10n.diveLog_deco_gf_tooltipFromSettings;
    } else {
      gfLabel = context.l10n.diveLog_deco_gf_chip(low, high);
      gfTooltip = null;
    }

    final gfStyle = textTheme.labelSmall?.copyWith(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      color: colorScheme.primary,
    );
    final stopsLabel = '${context.l10n.diveLog_deco_sectionDecoStops}:';
    final stopsLabelStyle = textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final chipStyle = textTheme.labelSmall?.copyWith(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      color: Colors.orange.shade800,
    );

    final gfChip = Container(
      padding: _chipPadding,
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
          width: 0.5,
        ),
      ),
      child: Text(gfLabel, style: gfStyle),
    );

    final stops = status.decoStops;
    final shown = Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (gfTooltip != null)
          Tooltip(message: gfTooltip, child: gfChip)
        else
          gfChip,
        if (stops.isNotEmpty) ...[
          Text(stopsLabel, style: stopsLabelStyle),
          ...stops.map(
            (stop) => Container(
              padding: _chipPadding,
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: Colors.orange.withValues(alpha: 0.3),
                  width: 0.5,
                ),
              ),
              child: Text(_stopLabel(stop, units), style: chipStyle),
            ),
          ),
        ],
      ],
    );

    return Semantics(
      // Spelled out rather than reusing the chip's compact label, whose
      // separators do not read aloud well. Localized, so a non-English app
      // does not stitch an English lead-in onto a translated qualifier. The
      // qualifier is the tooltip's own sentence, so a screen reader learns
      // the provenance too.
      label:
          '${context.l10n.diveLog_deco_gf_semantics(low, high)}'
          '${gfTooltip != null ? '. $gfTooltip' : ''}'
          '${status.decoStops.isNotEmpty ? '. ${context.l10n.diveLog_deco_sectionDecoStops}: ${status.decoStops.map((s) => '${s.durationFormatted} at ${units.formatDepth(s.depthMeters, decimals: 0)}').join(', ')}' : ''}',
      child: diveStatuses.isEmpty
          ? shown
          : ReservedHeight(
              minHeightFor: _stopRowHeights(
                context,
                units,
                gf: (gfLabel, gfStyle),
                stopsLabel: (stopsLabel, stopsLabelStyle),
                chipStyle: chipStyle,
              ),
              child: shown,
            ),
    );
  }

  /// How tall the stop row gets at a width, over every stop list of the
  /// dive: each list laid out as the row's [Wrap] lays it, from the chips'
  /// measured sizes in this card's text style, scale and depth unit.
  double Function(double width) _stopRowHeights(
    BuildContext context,
    UnitFormatter units, {
    required (String, TextStyle?) gf,
    required (String, TextStyle?) stopsLabel,
    required TextStyle? chipStyle,
  }) {
    final lists = distinctDecoStopLists(diveStatuses);
    if (lists.isEmpty) return (_) => 0;
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final look = [
      units.settings.depthUnit,
      scaler,
      direction,
      gf.$1,
      base.merge(gf.$2),
      stopsLabel.$1,
      base.merge(stopsLabel.$2),
      base.merge(chipStyle),
    ].join('|');
    final byWidth = (_reservedHeights[diveStatuses] ??= {})[look] ??= {};

    Size measure(String text, TextStyle? style, EdgeInsets inset) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final size = Size(
        painter.width + inset.horizontal,
        painter.height + inset.vertical,
      );
      painter.dispose();
      return size;
    }

    return (width) => byWidth[width] ??= () {
      final lead = [
        measure(gf.$1, gf.$2, _chipInset),
        measure(stopsLabel.$1, stopsLabel.$2, EdgeInsets.zero),
      ];
      final chips = <String, Size>{};
      var tallest = 0.0;
      for (final stops in lists) {
        final height = wrapHeight(
          [
            ...lead,
            for (final stop in stops)
              chips[_stopLabel(stop, units)] ??= measure(
                _stopLabel(stop, units),
                chipStyle,
                _chipInset,
              ),
          ],
          maxWidth: width,
          spacing: 4,
          runSpacing: 4,
        );
        tallest = math.max(tallest, height);
      }
      return tallest;
    }();
  }

  /// Display form of a recorded deco model.
  ///
  /// Only reached for the models [GradientFactorSource.recordedNonGfAlgorithm]
  /// recognizes, so this covers that whitelist; anything unexpected is shown
  /// as recorded rather than mangled.
  static String _algorithmLabel(String algorithm) {
    return switch (algorithm.trim().toLowerCase()) {
      'vpm' => 'VPM',
      'vpmb' || 'vpm-b' => 'VPM-B',
      'rgbm' => 'RGBM',
      'dciem' => 'DCIEM',
      _ => algorithm.trim(),
    };
  }
}
