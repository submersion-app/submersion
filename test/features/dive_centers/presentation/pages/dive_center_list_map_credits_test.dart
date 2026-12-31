import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_list_page.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_map_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/map_credits_clearance.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

class _FixedCenters extends StateNotifier<AsyncValue<List<DiveCenter>>>
    implements DiveCenterListNotifier {
  _FixedCenters(List<DiveCenter> centers) : super(AsyncValue.data(centers));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The map beside the dive center table opens its credits clear of the Add Dive
/// Center button, which used to cover them (issue #6197).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('desktop table view (${locale.languageCode})', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = kMapCreditsViewports['desktop']!;
      addTearDown(tester.view.reset);
      final createdAt = DateTime(2026);
      final router = GoRouter(
        initialLocation: '/dive-centers?view=map',
        routes: [
          GoRoute(
            path: '/dive-centers',
            builder: (_, _) => const DiveCenterListPage(),
          ),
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
            diveCenterListViewModeProvider.overrideWith(
              (ref) => ListViewMode.table,
            ),
            diveCenterListNotifierProvider.overrideWith(
              (ref) => _FixedCenters([
                DiveCenter(
                  id: 'center',
                  name: 'Reef Divers',
                  latitude: 12.34,
                  longitude: 98.76,
                  createdAt: createdAt,
                  updatedAt: createdAt,
                ),
              ]),
            ),
            diveCenterDiveCountProvider.overrideWith((ref, id) => 0),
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
      expect(find.byType(DiveCenterMapContent), findsOneWidget);

      await expectMapCreditsClearOfFab(tester);
    });
  }
}
