import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_map_content.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/maps/domain/entities/heat_map_point.dart';
import 'package:submersion/features/maps/presentation/providers/heat_map_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/map_credits_clearance.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The map view of the Dives list opens its credits clear of the Log Dive
/// button, which used to cover them (issue #6197).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> pumpMapView(
    WidgetTester tester, {
    required Size size,
    required Locale locale,
    ListViewMode mode = ListViewMode.detailed,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    const site = DiveSite(
      id: 'reef',
      name: 'Reef',
      location: GeoPoint(12.34, 98.76),
    );
    final router = GoRouter(
      initialLocation: '/dives?view=map',
      routes: [
        GoRoute(path: '/dives', builder: (_, _) => const DiveListPage()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(
            // Every credit line the map can show.
            settingsNotifier: MockSettingsNotifier(
              const AppSettings(mapNoaaCharts: true, mapSeamarks: true),
            ),
          ),
          diveListViewModeProvider.overrideWith((ref) => mode),
          sortedFilteredDivesProvider.overrideWithValue(
            AsyncValue.data([
              createTestDiveWithBottomTime(id: 'dive').copyWith(site: site),
            ]),
          ),
          diveActivityHeatMapProvider.overrideWithValue(
            const AsyncValue<List<HeatMapPoint>>.data(<HeatMapPoint>[]),
          ),
        ],
        child: MaterialApp.router(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    // Fixed pumps: a map's tile layer never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DiveMapContent), findsOneWidget);
  }

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('phone (${locale.languageCode})', (tester) async {
      await pumpMapView(
        tester,
        size: kMapCreditsViewports['phone']!,
        locale: locale,
      );
      await expectMapCreditsClearOfFab(tester);
    });

    testWidgets('desktop table view (${locale.languageCode})', (tester) async {
      await pumpMapView(
        tester,
        size: kMapCreditsViewports['desktop']!,
        locale: locale,
        mode: ListViewMode.table,
      );
      await expectMapCreditsClearOfFab(tester);
    });
  }
}
