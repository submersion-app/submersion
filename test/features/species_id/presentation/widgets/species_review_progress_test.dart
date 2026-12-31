import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/full_themes/tropical_theme.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_progress.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How many species are answered, under the Species to review title
/// (issue #5996), drawn in the app bar's colours.
void main() {
  double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  for (final (name, theme) in [
    ('Tropical light', tropicalLight),
    ('Tropical dark', tropicalDark),
    ('the default light', ThemeData.light()),
  ]) {
    testWidgets('on $name the count reads and the bar fills against the app '
        'bar', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: AppBar(
              title: const Text('Species to review'),
              bottom: const SpeciesReviewProgress(
                done: 1,
                total: 2,
                height: 40,
              ),
            ),
          ),
        ),
      );
      final bar = Color.alphaBlend(
        theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface,
        theme.scaffoldBackgroundColor,
      );
      final label = tester.widget<Text>(find.text('Answered 1 of 2'));
      expect(contrast(label.style!.color!, bar), greaterThanOrEqualTo(4.5));

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      // The fill shows against the bar, and against its own track.
      expect(contrast(progress.color!, bar), greaterThanOrEqualTo(3));
      final track = Color.alphaBlend(progress.backgroundColor!, bar);
      expect(contrast(progress.color!, track), greaterThanOrEqualTo(1.5));
    });
  }
}
