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

/// The deco stops of the moment in [statuses] whose chips need the most
/// room, or none for a dive that never needs a stop: what
/// [CompactDecoStatusCard] reserves room for, so it keeps one height through
/// the dive.
///
/// Room, not count: the chips wrap by width, so two lists of as many stops
/// can wrap onto different numbers of lines.
///
/// Kept per [statuses] list, which an analysis never changes: the card
/// rebuilds on every cursor move, and a long dive has thousands of moments.
List<DecoStop> mostDecoStops(List<DecoStatus> statuses) =>
    _mostDecoStops[statuses] ??= _scanMostDecoStops(statuses);

final _mostDecoStops = Expando<List<DecoStop>>('mostDecoStops');

List<DecoStop> _scanMostDecoStops(List<DecoStatus> statuses) {
  var most = const <DecoStop>[];
  var mostRoom = 0;
  for (final status in statuses) {
    final room = _chipRoom(status.decoStops);
    if (room > mostRoom) {
      most = status.decoStops;
      mostRoom = room;
    }
  }
  return most;
}

/// About how wide [stops]' chips lay out, in characters: each chip's label
/// (in metres; feet differ by a character at most) plus its padding and the
/// gap after it.
int _chipRoom(List<DecoStop> stops) {
  var room = 0;
  for (final stop in stops) {
    room += '${stop.durationFormatted} @ ${stop.depthFormatted()}'.length + 3;
  }
  return room;
}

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

  /// The longest stop list of the dive ([mostDecoStops]), which the card
  /// keeps room for at every moment, drawn invisibly and kept out of
  /// semantics (issue #5217).
  ///
  /// [status] follows the profile cursor, so without this the card grew and
  /// shrank as its stop chips came and went, moving everything below it:
  /// the media thumbnails jumped under a finger or a pointer sweeping them.
  final List<DecoStop> reserveStops;

  const CompactDecoStatusCard({
    super.key,
    required this.status,
    this.gfSource,
    this.subtitle,
    this.reserveStops = const [],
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

    final gfChip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
          width: 0.5,
        ),
      ),
      child: Text(
        gfLabel,
        style: textTheme.labelSmall?.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: colorScheme.primary,
        ),
      ),
    );

    Wrap row(List<DecoStop> stops) => Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (gfTooltip != null)
          Tooltip(message: gfTooltip, child: gfChip)
        else
          gfChip,
        if (stops.isNotEmpty) ...[
          Text(
            '${context.l10n.diveLog_deco_sectionDecoStops}:',
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          ...stops.map(
            (stop) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: Colors.orange.withValues(alpha: 0.3),
                  width: 0.5,
                ),
              ),
              child: Text(
                _stopLabel(stop, units),
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.orange.shade800,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    final shown = row(status.decoStops);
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
      child: reserveStops.isNotEmpty
          ? Stack(
              children: [
                // Takes the room the dive's longest stop list needs, unseen,
                // untouchable and unread, so the card never changes height.
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: row(reserveStops),
                ),
                shown,
              ],
            )
          : shown,
    );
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
