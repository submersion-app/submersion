import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The way into the Trim Calculator from a dive's Weights and buoyancy card
/// (issue #5976): a small trim figure of the logged rig, with no labels, its
/// verdict, and Check trim, the whole tile one button.
///
/// The figure follows the dive's profile cursor, as the rest of the card
/// does, and shows the safety-stop check (the model's anchor) with no
/// cursor, which is where the calculator opens. [dive] is the saved dive, as
/// the model reads it, so nothing typed in a sitting reworks the figure
/// before Save.
///
/// The verdict looks no surer than the log: with no lead recorded the tile
/// says so in its place, and lead whose spot is not known adds a note, which
/// the calculator gives on the lead's own chip.
class TrimPreviewTile extends ConsumerStatefulWidget {
  const TrimPreviewTile({
    super.key,
    required this.dive,
    required this.outcome,
    required this.units,
    required this.onPressed,
  });

  final Dive dive;
  final BuoyancyTwinOutcome outcome;
  final UnitFormatter units;
  final VoidCallback onPressed;

  /// The figure's width: small enough to sit beside the verdict on most
  /// phones, large enough to read the tilt. Off the spacing scale, as it
  /// sizes a drawing rather than a gap.
  static const double figureWidth = 112;

  /// The chevron after Check trim, a little under the label's line height.
  static const double _chevronSize = 18;

  /// The least room the verdict needs beside the figure, at text scale 1:
  /// a two-axis verdict in the longest locale (German) in two lines. With
  /// less, the verdict goes under the figure instead (issue #5976).
  static const double _minTextWidth = 180;

  @override
  ConsumerState<TrimPreviewTile> createState() => _TrimPreviewTileState();
}

class _TrimPreviewTileState extends ConsumerState<TrimPreviewTile> {
  TrimSceneBase? _base;

  /// The base for this dive, outcome and body, rebuilt only when one of
  /// them changes, so moving the cursor does not recompose the gear.
  TrimSceneBase _baseFor(double? height, double? mass, DiverSex? sex) {
    final b = _base;
    if (b != null &&
        identical(b.dive, widget.dive) &&
        identical(b.outcome, widget.outcome) &&
        b.heightCm == height &&
        b.bodyMassKg == mass &&
        b.sex == sex) {
      return b;
    }
    return _base = TrimSceneBase(
      dive: widget.dive,
      outcome: widget.outcome,
      heightCm: height,
      bodyMassKg: mass,
      sex: sex,
    );
  }

  ({Object key, double height})? _reserved;

  /// The height of the tallest verdict the figure can give, in the
  /// language, style and [width] at hand. The verdict keeps it whichever
  /// line the cursor brings, so the tile never changes height and moves the
  /// buoyancy chart below out from under the pointer (issue #5976).
  double _verdictHeight(BuildContext context, TextStyle? style, double width) {
    final inherited = DefaultTextStyle.of(context);
    var effective = inherited.style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final heightBehavior =
        inherited.textHeightBehavior ??
        DefaultTextHeightBehavior.maybeOf(context);
    final key = (width, effective, scaler, direction, locale, heightBehavior);
    final cached = _reserved;
    if (cached != null && cached.key == key) return cached.height;
    var tallest = 0.0;
    for (final line in trimVerdictLines(context.l10n)) {
      final painter = TextPainter(
        text: TextSpan(text: line, style: effective),
        textDirection: direction,
        textScaler: scaler,
        locale: locale,
        textHeightBehavior: heightBehavior,
      )..layout(maxWidth: width);
      if (painter.height > tallest) tallest = painter.height;
      painter.dispose();
    }
    _reserved = (key: key, height: tallest);
    return tallest;
  }

  @override
  Widget build(BuildContext context) {
    final height = ref.watch(latestDiverHeightProvider).value;
    final mass = ref.watch(latestDiverWeightProvider).value?.weightKg;
    final sex = ref.watch(diverBodyProfileProvider).value?.sex;
    // The shared cursor indexes the series the profile chart draws (#543).
    final profile = watchChartProfile(ref, widget.dive);
    final cursor = ref.watch(profileTrackingIndexProvider(widget.dive.id));
    // With no samples the model has only its rest state, and a moment asked
    // of it would lose the suit's lift; the readout below stays at rest too.
    final seconds =
        widget.outcome.result.samples.isNotEmpty &&
            cursor != null &&
            cursor >= 0 &&
            cursor < profile.length
        ? profile[cursor].timestamp
        : null;
    final scene = _baseFor(height, mass, sex).at(seconds);
    const pose = TrimPose.standard;
    final result = scene.trimIn(pose);

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final link = theme.textTheme.labelLarge?.copyWith(color: scheme.primary);
    // As the lead block below, no verdict without lead: it would be a guess
    // about missing data.
    final leadRecorded = widget.outcome.result.input.leadKg > 0;
    final spotUnknown = scene.elements.any((e) => e.spotUnknown);
    // No fill of its own: the figure's palette is toned against the page and
    // the card, and a container fill washed the body out in every light
    // theme. The outline edges the tile at 3:1 or more against the card.
    final shape = RoundedRectangleBorder(
      side: BorderSide(color: scheme.outline),
      borderRadius: BorderRadius.circular(Radii.r12),
    );

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: shape,
            onTap: widget.onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.s12,
                vertical: Spacing.s8,
              ),
              // Beside the verdict while there is room for it, above it on a
              // narrow card or with large text; the verdict and Check trim
              // are never cut short, as the side view cannot show roll.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final figure = SizedBox(
                    width: TrimPreviewTile.figureWidth,
                    // The verdict beside it says what the figure shows.
                    child: ExcludeSemantics(
                      child: TrimFigure(
                        scene: scene,
                        pose: pose,
                        result: result,
                        units: widget.units,
                        showChips: false,
                        maxFigureHeight:
                            TrimPreviewTile.figureWidth /
                            TrimFigureGeometry.aspect,
                      ),
                    ),
                  );
                  final room =
                      constraints.maxWidth -
                      TrimPreviewTile.figureWidth -
                      Spacing.s12;
                  final verdictStyle = theme.textTheme.titleSmall;
                  // Grown as the verdict's own text grows. Scaling the width
                  // as if it were a font size would hardly grow it: Android
                  // 14 and later scale large sizes less than small ones.
                  final fontSize = verdictStyle?.fontSize ?? 14;
                  final growth =
                      MediaQuery.textScalerOf(context).scale(fontSize) /
                      fontSize;
                  final stacked = room < TrimPreviewTile._minTextWidth * growth;
                  final text = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (leadRecorded)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: _verdictHeight(
                              context,
                              verdictStyle,
                              stacked ? constraints.maxWidth : room,
                            ),
                          ),
                          child: Text(
                            trimVerdictLine(result, l10n),
                            style: verdictStyle,
                          ),
                        ),
                      // The same at every moment of the dive, so neither
                      // note changes the tile's height under the cursor.
                      if (!leadRecorded || spotUnknown)
                        Text(
                          l10n.trim_card_leadNote(
                            leadRecorded
                                ? l10n.trim_chip_note
                                : l10n.buoyancy_leadNotRecorded,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: Spacing.s2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              l10n.trim_card_openCalculator,
                              style: link,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: TrimPreviewTile._chevronSize,
                            color: scheme.primary,
                          ),
                        ],
                      ),
                    ],
                  );
                  if (stacked) {
                    // Full width, as the Row is: a column would shrink to
                    // a one-line verdict, and the outline change width as
                    // the cursor changes the verdict.
                    return SizedBox(
                      width: constraints.maxWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          figure,
                          const SizedBox(height: Spacing.s8),
                          text,
                        ],
                      ),
                    );
                  }
                  return Row(
                    children: [
                      figure,
                      const SizedBox(width: Spacing.s12),
                      Expanded(child: text),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
