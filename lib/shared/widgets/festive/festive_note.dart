import 'package:flutter/material.dart';

import 'package:submersion/core/festive/festive_motif.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_effect_painter.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/festive/festive_day.dart';

String festiveName(AppLocalizations l10n, FestiveMotif motif) =>
    switch (motif) {
      FestiveMotif.newYear => l10n.festive_newYear_name,
      FestiveMotif.christmas => l10n.festive_christmas_name,
      FestiveMotif.easter => l10n.festive_easter_name,
      FestiveMotif.eidAlFitr => l10n.festive_eidAlFitr_name,
      FestiveMotif.eidAlAdha => l10n.festive_eidAlAdha_name,
      FestiveMotif.lunarNewYear => l10n.festive_lunarNewYear_name,
      FestiveMotif.diwali => l10n.festive_diwali_name,
      FestiveMotif.midAutumn => l10n.festive_midAutumn_name,
      FestiveMotif.orthodoxChristmas => l10n.festive_orthodoxChristmas_name,
      FestiveMotif.orthodoxEaster => l10n.festive_orthodoxEaster_name,
      FestiveMotif.hanukkah => l10n.festive_hanukkah_name,
      FestiveMotif.oceanDay => l10n.festive_oceanDay_name,
      FestiveMotif.marineDay => l10n.festive_marineDay_name,
    };

String festiveAbout(AppLocalizations l10n, FestiveMotif motif) =>
    switch (motif) {
      FestiveMotif.newYear => l10n.festive_newYear_about,
      FestiveMotif.christmas => l10n.festive_christmas_about,
      FestiveMotif.easter => l10n.festive_easter_about,
      FestiveMotif.eidAlFitr => l10n.festive_eidAlFitr_about,
      FestiveMotif.eidAlAdha => l10n.festive_eidAlAdha_about,
      FestiveMotif.lunarNewYear => l10n.festive_lunarNewYear_about,
      FestiveMotif.diwali => l10n.festive_diwali_about,
      FestiveMotif.midAutumn => l10n.festive_midAutumn_about,
      FestiveMotif.orthodoxChristmas => l10n.festive_orthodoxChristmas_about,
      FestiveMotif.orthodoxEaster => l10n.festive_orthodoxEaster_about,
      FestiveMotif.hanukkah => l10n.festive_hanukkah_about,
      FestiveMotif.oceanDay => l10n.festive_oceanDay_about,
      FestiveMotif.marineDay => l10n.festive_marineDay_about,
    };

/// "Today: Easter", or "These days: ..." where the exact day differs.
String festiveLine(AppLocalizations l10n, FestiveMotif motif) {
  final name = festiveName(l10n, motif);
  return motif.isApproximate
      ? l10n.festive_note_theseDays(name)
      : l10n.festive_note_today(name);
}

/// Says in two sentences what the festival is.
Future<void> showFestiveAbout(BuildContext context, FestiveMotif motif) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: FestiveMark(motif: motif, size: 48),
        title: Text(festiveName(context.l10n, motif)),
        content: Text(festiveAbout(context.l10n, motif)),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.common_action_close),
          ),
        ],
      ),
    );

/// The quiet line under the greeting on the home banner.
class FestiveNote extends StatelessWidget {
  const FestiveNote({super.key, required this.motif});

  final FestiveMotif motif;

  @override
  Widget build(BuildContext context) {
    // Its own node: without one the whole banner would read as the button.
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: () => showFestiveAbout(context, motif),
        borderRadius: BorderRadius.circular(Radii.r4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
          child: Text(
            festiveLine(context.l10n, motif),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// The festival's mark for an app bar; opens the same explanation.
///
/// Narrower than a usual action: on a phone a fourth full-width icon would
/// squeeze the title out (issue #3076).
class FestiveAction extends StatelessWidget {
  const FestiveAction({super.key, required this.motif});

  final FestiveMotif motif;

  static const Size _hitArea = Size(36, 48);

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: festiveLine(context.l10n, motif),
    onPressed: () => showFestiveAbout(context, motif),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      fixedSize: _hitArea,
      minimumSize: _hitArea,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: FestiveMark(motif: motif, size: 24),
  );
}

/// [FestiveAction] while a festival is on, and nothing on other days.
class FestiveTodayAction extends StatelessWidget {
  const FestiveTodayAction({super.key});

  @override
  Widget build(BuildContext context) => FestiveDay(
    builder: (context, motif) =>
        motif == null ? const SizedBox.shrink() : FestiveAction(motif: motif),
  );
}

/// The value of [festiveMenuEntry].
const String festiveMenuValue = 'festive';

/// The same mark as an overflow menu entry, for a bar with no room for it.
PopupMenuEntry<String> festiveMenuEntry(
  BuildContext context,
  FestiveMotif motif,
) => PopupMenuItem(
  value: festiveMenuValue,
  child: Row(
    children: [
      FestiveMark(motif: motif, size: 24),
      const SizedBox(width: Spacing.s12),
      Flexible(child: Text(festiveLine(context.l10n, motif))),
    ],
  ),
);

/// The drawing on a small round of sea, so that it shows on any theme.
class FestiveMark extends StatelessWidget {
  const FestiveMark({super.key, required this.motif, required this.size});

  final FestiveMotif motif;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _MarkPainter(motif));
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.motif);

  /// The banner's darker sea, in both themes.
  static const _sea = Color(0xFF0B2540);

  final FestiveMotif motif;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    canvas.drawPaint(Paint()..color = _sea);
    paintFestiveMark(canvas, motif, r * 0.68);
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => motif != oldDelegate.motif;
}
