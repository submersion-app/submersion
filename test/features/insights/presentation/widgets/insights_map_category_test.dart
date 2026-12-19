import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/nav_shortcut_pages.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_list_content.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/nav/nav_shortcuts.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The Map category (issue #5871): third in the Insights list, a detail pane
/// on desktop and a page of its own on a phone.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  Future<List<InsightsCategory>> categoriesIn(WidgetTester tester) async {
    late List<InsightsCategory> categories;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            categories = insightsCategoriesOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    return categories;
  }

  testWidgets('Map is the third category and opens at /insights/map', (
    tester,
  ) async {
    final categories = await categoriesIn(tester);
    expect(categories.take(3).map((c) => c.id), [
      'overview',
      'connections',
      'map',
    ]);
    final map = categories.singleWhere((c) => c.id == 'map');
    expect(map.location, '/insights/map');
    expect(map.title, 'Map');
  });

  testWidgets('on desktop the Map category fills the detail pane', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/insights',
      routes: [
        GoRoute(path: '/insights', builder: (_, _) => const InsightsPage()),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          siteMapAggregatesProvider.overrideWith((ref) async => const []),
          offMapDiveIdsProvider.overrideWith((ref) async => const []),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Map'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final page = tester.widget<InsightsMapPage>(find.byType(InsightsMapPage));
    expect(page.embedded, isTrue);
  });

  test('the Map page is a nav shortcut that opens the page alone', () {
    expect(navShortcutById('insights-map'), isNotNull);
    final page = kNavShortcutPages['insights-map']!(const {});
    expect(page, isA<InsightsMapPage>());
    expect((page as InsightsMapPage).embedded, isFalse);
  });
}
