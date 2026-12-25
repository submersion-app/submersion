import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:drift/drift.dart' show Value;
import 'package:submersion/features/cylinder_passports/domain/entities/passport_usage.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/tag_fill.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/data/services/passport_adoption_service.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/core/database/database.dart' hide TankPresets;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_passport_payload.dart';
import 'package:submersion/features/cylinder_passports/presentation/pages/foreign_passport_page.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

void main() {
  const id = '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab';
  late String? savedIntlLocale;
  setUp(() {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntlLocale);

  final full = CylinderPassportPayload(
    passportId: id,
    writtenOn: DateTime(2026, 9, 25),
    name: 'Club 10',
    serial: 'AB12345',
    volumeL: 10,
    workingPressureBar: 300,
    material: TankMaterial.steel,
    valve: PassportValve.din,
    lastHydro: DateTime(2024, 6, 14),
    lastVip: DateTime(2026, 3, 2),
    o2Clean: true,
  );

  Future<AppLocalizations> pump(
    WidgetTester tester,
    CylinderPassportPayload? tag, {
    MockSettingsNotifier? settings,
    List<PassportUsageDive> usage = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 2000);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          passportUsageProvider(id).overrideWith((ref) async => usage),
        ],
        child: ForeignPassportPage(tag: tag),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(
      tester.element(find.byType(ForeignPassportPage)),
    );
  }

  testWidgets('a cylinder used before says so above the spec (#2650)', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      full,
      usage: [
        PassportUsageDive(diveId: 'd1', dateTime: DateTime.utc(2025, 3, 12)),
      ],
    );
    final title = find.text(l10n.passport_usage_foreignTitle(1));
    expect(title, findsOneWidget);
    // Directly under "not in your gear", above the spec rows.
    expect(
      tester.getTopLeft(title).dy,
      greaterThan(
        tester.getTopLeft(find.text(l10n.passport_foreign_notInGear)).dy,
      ),
    );
    expect(
      tester.getTopLeft(title).dy,
      lessThan(
        tester
            .getTopLeft(
              find.text(attributeLabel(l10n, EquipmentAttrKeys.volumeL)),
            )
            .dy,
      ),
    );
  });

  testWidgets('a cylinder never used shows no usage card (#2650)', (
    tester,
  ) async {
    final l10n = await pump(tester, full);
    expect(find.textContaining('You have used'), findsNothing);
    expect(find.text(l10n.passport_foreign_notInGear), findsOneWidget);
  });

  testWidgets('shows the snapshot the tag carries', (tester) async {
    final l10n = await pump(tester, full);
    expect(find.text('Club 10'), findsOneWidget);
    expect(find.text(l10n.passport_foreign_serial('AB12345')), findsOneWidget);
    expect(find.text(l10n.passport_foreign_notInGear), findsOneWidget);
    expect(find.text('10 L'), findsOneWidget);
    expect(find.text('300 bar'), findsOneWidget);
    expect(find.text('Steel'), findsOneWidget);
    expect(find.text(l10n.passport_foreign_o2Clean), findsOneWidget);
    expect(find.textContaining('2024'), findsWidgets);
    expect(find.text(l10n.passport_foreign_noDetails), findsNothing);
  });

  const al80 = CylinderPassportPayload(
    passportId: id,
    volumeL: 11.1,
    workingPressureBar: 207,
  );

  testWidgets('tank volume keeps its decimal in liters', (tester) async {
    await pump(tester, al80);
    expect(find.text('11.1 L'), findsOneWidget);
  });

  testWidgets('tank volume reads as rated gas capacity in cubic feet', (
    tester,
  ) async {
    final settings = MockSettingsNotifier();
    await settings.setVolumeUnit(VolumeUnit.cubicFeet);
    await pump(tester, al80, settings: settings);
    final rated = TankPresets.matchBySpecs(11.1, 207)!.ratedCapacityCuft!;
    expect(find.text('${rated.round()} cuft'), findsOneWidget);
  });

  testWidgets('an identity-only tag says it carries no details', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      CylinderPassportPayload(passportId: id, writtenOn: DateTime(2026, 9, 25)),
    );
    expect(find.text(l10n.passport_foreign_defaultName), findsOneWidget);
    expect(find.text(l10n.passport_foreign_noDetails), findsOneWidget);
  });

  testWidgets('a newer format is noted', (tester) async {
    final l10n = await pump(
      tester,
      const CylinderPassportPayload(passportId: id, formatVersion: 2),
    );
    expect(find.text(l10n.passport_scan_newerFormat), findsOneWidget);
  });

  testWidgets('a route with no readable tag says so', (tester) async {
    final l10n = await pump(tester, null);
    expect(find.text(l10n.passport_tag_linkInvalid), findsOneWidget);
  });

  test('the location round trips the tag', () {
    final location = foreignPassportLocation(full);
    expect(location, startsWith('/equipment/tag?t='));
    final t = Uri.parse(location).queryParameters['t'];
    expect(foreignTagFromQuery(t), full);
    expect(foreignTagFromQuery(null), isNull);
    expect(foreignTagFromQuery('nonsense'), isNull);
  });

  final tagFill = TagFill(
    id: '3f0c2b8e-6a1d-4c47-9e2a-5b7d8c9e0f11',
    filledAt: DateTime.utc(2026, 9, 28, 9, 30),
    o2Percent: 21,
    hePercent: 35,
    pressureBar: 232,
    filledBy: 'Blue Hole',
  );

  testWidgets("shows the tag's last fill, and to analyse it", (tester) async {
    final l10n = await pump(tester, full.copyWith(fill: tagFill));
    expect(find.text(l10n.passport_foreign_lastFill), findsOneWidget);
    expect(find.textContaining('Tx 21/35'), findsOneWidget);
    expect(find.textContaining('232 bar'), findsOneWidget);
    expect(find.text(l10n.passport_fill_station('Blue Hole')), findsOneWidget);
    expect(find.text(l10n.passport_fill_analyseBeforeDiving), findsOneWidget);
  });

  testWidgets("the tag's fill pressure follows the diver's units", (
    tester,
  ) async {
    final settings = MockSettingsNotifier();
    await settings.setPressureUnit(PressureUnit.psi);
    await pump(tester, full.copyWith(fill: tagFill), settings: settings);
    expect(find.textContaining('psi'), findsWidgets);
    expect(find.textContaining('232 bar'), findsNothing);
  });

  testWidgets("the fill's date is the viewer's own day", (tester) async {
    // Late evening in the Americas, already the next day in UTC.
    final at = DateTime.utc(2026, 9, 29, 2, 30);
    final late = TagFill(
      id: tagFill.id,
      filledAt: at,
      o2Percent: 32,
      hePercent: 0,
    );
    await pump(tester, full.copyWith(fill: late));
    const units = UnitFormatter(AppSettings());
    expect(find.textContaining(units.formatDate(at.toLocal())), findsOne);
    if (at.toLocal().day != at.day) {
      expect(find.textContaining(units.formatDate(at)), findsNothing);
    }
  });

  testWidgets('a fill with no pressure shows no placeholder for it', (
    tester,
  ) async {
    final noPressure = TagFill(
      id: tagFill.id,
      filledAt: tagFill.filledAt,
      o2Percent: 32,
      hePercent: 0,
    );
    await pump(tester, full.copyWith(fill: noPressure));
    expect(find.textContaining('EAN32 · '), findsOneWidget);
    expect(find.textContaining('--'), findsNothing);
  });

  testWidgets('a tag with only a fill does not say it has no details', (
    tester,
  ) async {
    final bare = CylinderPassportPayload(
      passportId: full.passportId,
      writtenOn: full.writtenOn,
      fill: tagFill,
    );
    final l10n = await pump(tester, bare);
    expect(find.text(l10n.passport_foreign_lastFill), findsOneWidget);
    expect(find.text(l10n.passport_foreign_noDetails), findsNothing);
  });

  testWidgets('a tag without a fill shows none', (tester) async {
    final l10n = await pump(tester, full);
    expect(find.text(l10n.passport_foreign_lastFill), findsNothing);
  });

  testWidgets('Use on a dive opens a new dive with the cylinder', (
    tester,
  ) async {
    Object? extra;
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: foreignPassportLocation(full),
      routes: [
        GoRoute(
          path: '/equipment/tag',
          builder: (context, state) => ForeignPassportPage(
            tag: foreignTagFromQuery(state.uri.queryParameters['t']),
          ),
        ),
        GoRoute(
          path: '/dives/new',
          builder: (context, state) {
            extra = state.extra;
            return const Text('new dive');
          },
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          // Never used: the page as it was before usage counting (#2650).
          passportUsageProvider(id).overrideWith((ref) async => const []),
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('foreign_useOnDive')));
    await tester.pumpAndSettle();
    expect(find.text('new dive'), findsOneWidget);
    final tank = (extra! as DivePrefill).tank!;
    expect(tank.volume, 10);
    expect(tank.workingPressure, 300);
  });

  testWidgets("Use on a dive takes the tag's fill as the mix", (tester) async {
    Object? extra;
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: foreignPassportLocation(full.copyWith(fill: tagFill)),
      routes: [
        GoRoute(
          path: '/equipment/tag',
          builder: (context, state) => ForeignPassportPage(
            tag: foreignTagFromQuery(state.uri.queryParameters['t']),
          ),
        ),
        GoRoute(
          path: '/dives/new',
          builder: (context, state) {
            extra = state.extra;
            return const Text('new dive');
          },
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          // Never used: the page as it was before usage counting (#2650).
          passportUsageProvider(id).overrideWith((ref) async => const []),
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('foreign_useOnDive')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('foreign_useOnDive')));
    await tester.pumpAndSettle();
    final mix = (extra! as DivePrefill).tank!.gasMix;
    expect((mix.o2, mix.he), (21.0, 35.0));
  });

  testWidgets('Add to my gear creates the cylinder and opens its passport', (
    tester,
  ) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: foreignPassportLocation(full),
      routes: [
        GoRoute(
          path: '/equipment/tag',
          builder: (context, state) => ForeignPassportPage(
            tag: foreignTagFromQuery(state.uri.queryParameters['t']),
          ),
        ),
        GoRoute(
          path: '/equipment/:id/passport',
          builder: (context, state) =>
              Text('passport ${state.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          // Never used: the page as it was before usage counting (#2650).
          passportUsageProvider(id).overrideWith((ref) async => const []),
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('foreign_addToGear')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('passport '), findsOneWidget);
  });

  /// Pumps the foreign page for [full] with an adoption service that fails
  /// with [error], taps Add to my gear, and returns the strings.
  Future<AppLocalizations> addFailingWith(
    WidgetTester tester,
    Object error, {
    List<dynamic> extra = const [],
  }) async {
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: foreignPassportLocation(full),
      routes: [
        GoRoute(
          path: '/equipment/tag',
          builder: (context, state) => ForeignPassportPage(
            tag: foreignTagFromQuery(state.uri.queryParameters['t']),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          passportAdoptionServiceProvider.overrideWithValue(
            _FailingAdoption(error),
          ),
          ...extra,
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ForeignPassportPage)),
    );
    await tester.tap(find.byKey(const Key('foreign_addToGear')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    return l10n;
  }

  testWidgets('a tag held by another cylinder names the holder', (
    tester,
  ) async {
    final db = await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    await tester.runAsync(() async {
      final t = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: 'eq-held',
              name: 'Dad 12',
              type: 'tank',
              createdAt: t,
              updatedAt: t,
              diverId: const Value(null),
            ),
          );
    });
    final l10n = await addFailingWith(tester, const PassportIdInUse('eq-held'));
    expect(find.text(l10n.passport_tag_linkInUse('Dad 12')), findsOneWidget);
    // The button is usable again.
    final button = tester.widget<OutlinedButton>(
      find.byKey(const Key('foreign_addToGear')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a held tag whose holder cannot be read still recovers', (
    tester,
  ) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final l10n = await addFailingWith(
      tester,
      const PassportIdInUse('eq-held'),
      extra: [
        equipmentRepositoryProvider.overrideWithValue(_BrokenEquipment()),
      ],
    );
    expect(find.text(l10n.passport_tag_linkInUse('eq-held')), findsOneWidget);
    final button = tester.widget<OutlinedButton>(
      find.byKey(const Key('foreign_addToGear')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a failed add says so and stays on the page', (tester) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final l10n = await addFailingWith(tester, StateError('database is locked'));
    expect(find.text(l10n.passport_foreign_addFailed), findsOneWidget);
    expect(find.byType(ForeignPassportPage), findsOneWidget);
  });

  testWidgets('a view-only browser shows the tag and offers nothing to do '
      'with it (issue #4165)', (tester) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    final l10n = await pump(tester, full);
    expect(find.text('Club 10'), findsOneWidget);
    expect(find.text(l10n.passport_foreign_useOnDive), findsNothing);
    expect(find.text(l10n.passport_foreign_addToGear), findsNothing);
  });
}

class _BrokenEquipment extends EquipmentRepository {
  @override
  Future<EquipmentItem?> getEquipmentById(String id) async =>
      throw StateError('database is locked');
}

class _FailingAdoption extends PassportAdoptionService {
  _FailingAdoption(this.error);

  final Object error;

  @override
  Future<EquipmentItem> adopt(
    CylinderPassportPayload tag, {
    required String? diverId,
    required String fallbackName,
    DateTime? now,
  }) async => throw error;
}
