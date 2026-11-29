import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/presentation/pages/gear_catalogue_review_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_notice.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/equipment_query_fakes.dart';
import '../../../../helpers/mock_providers.dart';

/// The gear list's way in to the catalogue review (issue #5196): its
/// notice and its overflow menu entry.
final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [
      EquipmentCatalogueRecord(
        id: 'apeks-mtx-r',
        manufacturer: 'Apeks',
        model: 'MTX-R',
        type: EquipmentType.secondStage,
        attributes: {'cold_water_rated': true},
      ),
    ],
  ),
);

const _items = [
  EquipmentItem(
    id: 'g1',
    name: 'Primary',
    type: EquipmentType.secondStage,
    brand: 'Apeks',
    model: 'MTX-R',
  ),
];

const _notice = 'Catalogue details are available for your gear';

void main() {
  late String? savedIntl;
  setUp(() {
    savedIntl = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntl);

  Future<ProviderContainer> pumpList(
    WidgetTester tester, {
    List<EquipmentItem> items = _items,
    EquipmentFilterState filter = const EquipmentFilterState(),
    ListViewMode mode = ListViewMode.detailed,
    bool showAppBar = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 1000);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              Scaffold(body: EquipmentListContent(showAppBar: showAppBar)),
        ),
        GoRoute(
          path: kGearCatalogueReviewRoute,
          builder: (_, _) => const GearCatalogueReviewPage(),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        allDiversProvider.overrideWith((ref) async => const []),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        equipmentByStatusProvider.overrideWith((ref, status) => items),
        activeEquipmentProvider.overrideWith((ref) async => items),
        allEquipmentProvider.overrideWith((ref) async => items),
        serviceDueEquipmentProvider.overrideWith((ref, _) async => const []),
        fakeEquipmentQueryIds(),
        equipmentListViewModeProvider.overrideWith((ref) => mode),
        equipmentCatalogueProvider.overrideWith((ref) async => _catalogue),
        equipmentFilterProvider.overrideWith((ref) => filter),
      ].cast(),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('the notice shows and opens the page', (tester) async {
    await pumpList(tester);
    expect(find.text(_notice), findsOneWidget);
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Catalogue details for your gear'), findsOneWidget);
  });

  testWidgets('dismissing hides the notice until a new pair', (tester) async {
    final container = await pumpList(tester);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text(_notice), findsNothing);
    expect(container.read(gearCatalogueNoticeSeenNotifierProvider), {
      container.read(gearCataloguePairsProvider).value!.single.key,
    });
  });

  testWidgets('the notice hides while a filter is active', (tester) async {
    await pumpList(
      tester,
      filter: const EquipmentFilterState(type: EquipmentType.secondStage),
    );
    expect(find.text(_notice), findsNothing);
  });

  testWidgets('no notice when nothing pairs', (tester) async {
    await pumpList(
      tester,
      items: const [
        EquipmentItem(
          id: 'g2',
          name: 'Wing',
          type: EquipmentType.wing,
          brand: 'Halcyon',
          model: 'Eclipse',
        ),
      ],
    );
    expect(find.text(_notice), findsNothing);
  });

  // The notice is in each of the list's layouts (issue #5196).
  testWidgets('the notice shows in table mode', (tester) async {
    await pumpList(tester, mode: ListViewMode.table);
    expect(find.text(_notice), findsOneWidget);
  });

  testWidgets('the notice shows under the pane header', (tester) async {
    await pumpList(tester, showAppBar: false);
    expect(find.text(_notice), findsOneWidget);
  });

  testWidgets('the menu opens the page', (tester) async {
    await pumpList(tester);
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check gear against equipment catalogue'));
    await tester.pumpAndSettle();
    expect(find.text('Catalogue details for your gear'), findsOneWidget);
  });
}
