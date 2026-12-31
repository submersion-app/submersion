import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/settings/presentation/pages/visibility_scales_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The Visibility scales page (issue #5212): one row per water type, each
/// opening that water's preset picker.
void main() {
  Future<void> pumpPage(
    WidgetTester tester, [
    AppSettings settings = const AppSettings(),
  ]) async {
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(settings),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: VisibilityScalesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  ListTile rowOf(WidgetTester tester, String title) => tester.widget<ListTile>(
    find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
  );

  /// The row's subtitle, its non-breaking spaces read as spaces.
  String? subtitleOf(WidgetTester tester, String title) =>
      (rowOf(tester, title).subtitle as Text?)?.data?.replaceAll('\u00a0', ' ');

  testWidgets('lists salt, fresh and brackish with fresh and brackish '
      'following salt', (tester) async {
    await pumpPage(tester);

    expect(find.text('Visibility scales'), findsOneWidget);
    expect(find.text('Salt Water'), findsOneWidget);
    expect(find.text('Fresh Water'), findsOneWidget);
    expect(find.text('Brackish'), findsOneWidget);
    expect(find.text('Tropical'), findsOneWidget);
    expect(find.text('Same as salt'), findsNWidgets(2));
    expect(subtitleOf(tester, 'Fresh Water'), 'Uses the salt water scale');
    expect(
      subtitleOf(tester, 'Salt Water'),
      'Excellent 30 m+ · Good 15-30 m\nModerate 5-15 m · Poor under 5 m',
    );
  });

  testWidgets('a fresh scale shows its own preset and bands', (tester) async {
    await pumpPage(
      tester,
      const AppSettings(
        visibilityScaleFreshPreset: VisibilityScalePreset.coldWater,
      ),
    );
    expect(find.text('Cold water / Inland'), findsOneWidget);
    expect(
      subtitleOf(tester, 'Fresh Water'),
      'Excellent 12 m+ · Good 6-12 m\nModerate 2-6 m · Poor under 2 m',
    );
  });

  testWidgets('picking a fresh preset updates the fresh row', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('Fresh Water'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Temperate'));
    await tester.pumpAndSettle();

    expect(find.text('Temperate'), findsOneWidget);
    expect(find.text('Same as salt'), findsOneWidget);
  });

  testWidgets('band ranges follow the diver depth unit', (tester) async {
    await pumpPage(tester, const AppSettings(depthUnit: DepthUnit.feet));
    expect(subtitleOf(tester, 'Salt Water'), contains('ft'));
    expect(subtitleOf(tester, 'Salt Water'), isNot(contains(' m')));
  });

  testWidgets('a custom fresh scale with a missing threshold reads as Same '
      'as salt, the scale that applies', (tester) async {
    await pumpPage(
      tester,
      const AppSettings(
        visibilityScaleFreshPreset: VisibilityScalePreset.custom,
        visibilityScaleFreshExcellentM: 12,
      ),
    );
    expect(find.text('Custom'), findsNothing);
    expect(subtitleOf(tester, 'Fresh Water'), 'Uses the salt water scale');
  });
}
