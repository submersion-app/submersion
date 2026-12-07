import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart' hide DiveSite;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_list_content.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/shared_items_fixture.dart';
import '../../../../helpers/test_database.dart';

/// The site list's Edit action (issue #1973) opens the bulk edit page with
/// the checked sites.
void main() {
  late SharedPreferences prefs;
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    await seedDivers(db, ['d2']);
    await seedSite(db, 'a', owner: 'd2', name: 'Alpha');
    await seedSite(db, 'b', owner: 'd2', name: 'Bravo');
  });

  tearDown(tearDownTestDatabase);

  testWidgets('Edit opens the bulk edit page with the checked sites', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1200, 1200);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const Scaffold(body: SiteListContent(showAppBar: false)),
        ),
        GoRoute(
          path: '/sites/bulk-edit',
          name: 'bulkEditSites',
          builder: (context, state) => Scaffold(
            body: Column(
              children: [
                Text('edit ${((state.extra as List?) ?? const []).join(',')}'),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('back'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd2'),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await enterSelectionViaMenu(tester);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bravo'));
    await tester.pumpAndSettle();

    final direct = find.byKey(const ValueKey('selection_action_edit'));
    if (direct.evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_menu_edit')));
    } else {
      await tester.tap(direct);
    }
    await tester.pumpAndSettle();

    expect(find.text('edit a,b'), findsOneWidget);

    // Backing out saves nothing, so the checked sites stay checked.
    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
  });
}
