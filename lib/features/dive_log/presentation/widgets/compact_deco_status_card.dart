import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/gradient_factor_source.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';
import 'package:submersion/features/dive_log/presentation/info/deco_status_info.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_card_title.dart';
import 'package:submersion/features/dive_log/presentation/widgets/deco_stop_reserve.dart';

/// Everything that sizes the stop row's text, as [Text] applies it: the
/// depth unit, the device's text settings, and the labels' effective
/// styles. A record, so it compares by value: a [TextStyle]'s `toString`
/// is only its type name outside debug builds.
typedef _RowLook = ({
  DepthUnit depthUnit,
  TextScaler scaler,
  TextDirection direction,
  Locale? locale,
  TextHeightBehavior? heightBehavior,
  TextWidthBasis widthBasis,
  bool softWrap,
  int? maxLines,
  String gfLabel,
  TextStyle gfStyle,
  String stopsLabel,
  TextStyle stopsStyle,
  TextStyle chipStyle,
});

/// What one look has measured: each label's one-line size, and the row's
/// least height at each width it has been laid out at.
class _RowSizes {
  final Map<String, Size> natural = {};
  final Map<double, double> heights = {};
}

/// The stop row's sizes, kept per dive (its statuses list) and per look:
/// the card rebuilds on every cursor move, and nothing measured changes
/// between moments.
final _rowSizes = Expando<Map<_RowLook, _RowSizes>>('decoStopRowSizes');

/// The gap between the stop row's chips, along a line and between lines.
const double _rowGap = Spacing.s4;

/// A chip's border width: off the spacing scale, as a hairline is.
const double _chipBorderWidth = 0.5;

/// A stop chip's and the gradient factor chip's padding.
const EdgeInsets _chipPadding = EdgeInsets.symmetric(
  horizontal: Spacing.s6,
  vertical: Spacing.s2,
);

/// What a chip adds around its text: its padding, and the border its
/// decoration adds to a [Container]'s size.
final EdgeInsets _chipInset =
    _chipPadding + const EdgeInsets.all(_chipBorderWidth);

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

  /// The deco zone at [status]'s moment in meters, negative above the
  /// surface (issue #5275). Null on a dive that owed no deco.
  final double? decoZoneMeters;

  const CompactDecoStatusCard({
    super.key,
    required this.status,
    this.gfSource,
    this.subtitle,
    this.diveStatuses = const [],
    this.decoZoneMeters,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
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
            hasDecoZone: decoZoneMeters != null,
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

        if (decoZoneMeters case final zone?)
          Expanded(
            child: _buildCompactMetric(
              context,
              value: zone > 0 ? units.formatDepth(zone) : '-',
              label: context.l10n.diveLog_legend_label_decoZone,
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
            _fittedLine(
              value,
              textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            // One line, as the value: NDL becomes Ceiling as the cursor
            // enters deco, and a label that wrapped at a large text size
            // changed the card's height (issue #5217).
            _fittedLine(
              label,
              textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [text] shrunk to fit on one line, on a line of constant height: scaled
  /// text is shorter, and the card must not move with it (issue #5217).
  Widget _fittedLine(String text, TextStyle? style) => Stack(
    alignment: Alignment.center,
    children: [
      ExcludeSemantics(child: Text('', style: style)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, maxLines: 1, style: style),
      ),
    ],
  );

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
        borderRadius: BorderRadius.circular(Radii.r4),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
          width: _chipBorderWidth,
        ),
      ),
      child: Text(gfLabel, style: gfStyle),
    );

    final stops = status.decoStops;
    final shown = Wrap(
      spacing: _rowGap,
      runSpacing: _rowGap,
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
                borderRadius: BorderRadius.circular(Radii.r4),
                border: Border.all(
                  color: Colors.orange.withValues(alpha: 0.3),
                  width: _chipBorderWidth,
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
  /// sizes measured as [Text] renders them here (style, Bold Text, spacing
  /// overrides, scale, locale), wrapping inside a chip wider than the line.
  double Function(double width) _stopRowHeights(
    BuildContext context,
    UnitFormatter units, {
    required (String, TextStyle?) gf,
    required (String, TextStyle?) stopsLabel,
    required TextStyle? chipStyle,
  }) {
    final lists = distinctDecoStopLists(diveStatuses);
    if (lists.isEmpty) return (_) => 0;

    final defaults = DefaultTextStyle.of(context);
    final bold = MediaQuery.boldTextOf(context);
    final lineHeight = MediaQuery.maybeLineHeightScaleFactorOverrideOf(context);
    final letterSpacing = MediaQuery.maybeLetterSpacingOverrideOf(context);
    final wordSpacing = MediaQuery.maybeWordSpacingOverrideOf(context);
    // As Text.build makes its style.
    TextStyle effective(TextStyle? style) {
      var result = defaults.style.merge(style);
      if (bold) {
        result = result.merge(const TextStyle(fontWeight: FontWeight.bold));
      }
      if (lineHeight != null || letterSpacing != null || wordSpacing != null) {
        result = result.merge(
          TextStyle(
            height: lineHeight,
            letterSpacing: letterSpacing,
            wordSpacing: wordSpacing,
          ),
        );
      }
      return result;
    }

    final _RowLook look = (
      depthUnit: units.settings.depthUnit,
      scaler: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
      heightBehavior:
          defaults.textHeightBehavior ??
          DefaultTextHeightBehavior.maybeOf(context),
      widthBasis: defaults.textWidthBasis,
      softWrap: defaults.softWrap,
      maxLines: defaults.maxLines,
      gfLabel: gf.$1,
      gfStyle: effective(gf.$2),
      stopsLabel: stopsLabel.$1,
      stopsStyle: effective(stopsLabel.$2),
      chipStyle: effective(chipStyle),
    );
    final sizes = (_rowSizes[diveStatuses] ??= {})[look] ??= _RowSizes();

    Size measure(String text, TextStyle style, double maxWidth) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: look.direction,
        textScaler: look.scaler,
        locale: look.locale,
        textHeightBehavior: look.heightBehavior,
        textWidthBasis: look.widthBasis,
        maxLines: look.maxLines,
      )..layout(maxWidth: look.softWrap ? maxWidth : double.infinity);
      final size = painter.size;
      painter.dispose();
      return size;
    }

    return (width) => sizes.heights[width] ??= () {
      // A child at a line of [width]: its one-line size, measured once per
      // look, unless that overruns the line, when its text wraps inside it
      // as Text's does.
      Size sized(String kind, String text, TextStyle style, EdgeInsets inset) {
        final natural = sizes.natural['$kind:$text'] ??= measure(
          text,
          style,
          double.infinity,
        );
        final room = math.max(0.0, width - inset.horizontal);
        final laid = natural.width <= room
            ? natural
            : measure(text, style, room);
        return Size(
          math.min(laid.width, room) + inset.horizontal,
          laid.height + inset.vertical,
        );
      }

      final lead = [
        sized('gf', look.gfLabel, look.gfStyle, _chipInset),
        sized('label', look.stopsLabel, look.stopsStyle, EdgeInsets.zero),
      ];
      var tallest = 0.0;
      for (final stops in lists) {
        final height = wrapHeight(
          [
            ...lead,
            for (final stop in stops)
              sized(
                'chip',
                _stopLabel(stop, units),
                look.chipStyle,
                _chipInset,
              ),
          ],
          maxWidth: width,
          spacing: _rowGap,
          runSpacing: _rowGap,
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
