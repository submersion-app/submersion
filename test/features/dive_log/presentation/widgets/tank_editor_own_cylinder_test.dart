import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_fill_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_editor.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/folded_groups.dart';

class _PresetListNotifier
    extends StateNotifier<AsyncValue<List<TankPresetEntity>>>
    implements TankPresetListNotifier {
  _PresetListNotifier(List<TankPresetEntity> presets)
    : super(AsyncValue.data(presets));

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

EquipmentItem _tank(
  String name, {
  double? volumeL,
  double? workingPressureBar,
  String? material,
  EquipmentStatus status = EquipmentStatus.active,
}) => EquipmentItem(
  id: '',
  name: name,
  type: EquipmentType.tank,
  status: status,
  attributes: [
    if (volumeL != null)
      EquipmentAttribute(
        id: '',
        equipmentId: '',
        key: EquipmentAttrKeys.volumeL,
        valueNum: volumeL,
      ),
    if (workingPressureBar != null)
      EquipmentAttribute(
        id: '',
        equipmentId: '',
        key: EquipmentAttrKeys.workingPressureBar,
        valueNum: workingPressureBar,
      ),
    if (material != null)
      EquipmentAttribute(
        id: '',
        equipmentId: '',
        key: EquipmentAttrKeys.tankMaterial,
        valueText: material,
      ),
  ],
);

/// Issue #2599: the tank editor's "My cylinders" picker is the bridge from a
/// cylinder in the diver's gear to a dive tank. It copies the cylinder into
/// the tank (the tank never links to it) and hands it to the host, which
/// adds it to the dive's equipment.
void main() {
  late EquipmentItem faber;
  late EquipmentItem bare;
  late EquipmentItem spare;
  late EquipmentItem regulator;

  setUp(() async {
    await setUpTestDatabase();
    final repo = EquipmentRepository();
    faber = await repo.createEquipment(
      _tank(
        'Faber 12',
        volumeL: 12,
        workingPressureBar: 232,
        material: 'steel',
      ),
    );
    bare = await repo.createEquipment(
      _tank('Rental AL80', volumeL: 11.1, workingPressureBar: 207),
    );
    spare = await repo.createEquipment(
      _tank('Old twinset', volumeL: 24, status: EquipmentStatus.spare),
    );
    regulator = await repo.createEquipment(
      const EquipmentItem(
        id: '',
        name: 'Apeks XTX50',
        type: EquipmentType.regulator,
      ),
    );
    const passportId = '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab';
    await CylinderPassportRepository().assignPassportId(
      equipmentId: faber.id,
      passportId: passportId,
    );
    final t = DateTime(2026, 9, 20);
    await CylinderFillRepository().create(
      CylinderFill(
        id: '',
        passportId: passportId,
        equipmentId: faber.id,
        filledAt: t,
        o2Percent: 32,
        createdAt: t,
        updatedAt: t,
      ),
    );
  });
  tearDown(tearDownTestDatabase);

  Future<AppLocalizations> pump(
    WidgetTester tester, {
    required void Function(DiveTank) onChanged,
    Future<void> Function(EquipmentItem)? onOwnCylinderUsed,
    List<EquipmentItem>? gear,
    List<dynamic> extra = const [],
    DiveTank tank = const DiveTank(id: 'tank-1'),
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final presets = TankPresets.all.map(TankPresetEntity.fromBuiltIn).toList();
    final active = gear ?? [faber, bare, spare, regulator];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          tankPresetListNotifierProvider.overrideWith(
            (ref) => _PresetListNotifier(presets),
          ),
          tankPresetsProvider.overrideWith((ref) => Future.value(presets)),
          activeEquipmentProvider.overrideWith((ref) async => active),
          ...extra,
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: TankEditor(
                tank: tank,
                tankNumber: 1,
                onChanged: onChanged,
                onOwnCylinderUsed: onOwnCylinderUsed,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(TankEditor)));
  }

  final pickerButton = find.byKey(const Key('tank-from-own-cylinder'));

  Future<void> pick(WidgetTester tester, EquipmentItem item) async {
    await tester.tap(pickerButton);
    await tester.pumpAndSettle();
    await openFoldedGroups(tester);
    await tester.tap(find.text(item.name));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a picked cylinder fills spec and newest fill, and joins the '
      'dive gear', (tester) async {
    DiveTank? changed;
    EquipmentItem? used;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (item) async => used = item,
    );
    await pick(tester, faber);

    expect(changed!.volume, 12);
    expect(changed!.workingPressure, 232);
    expect(changed!.material, TankMaterial.steel);
    expect(changed!.gasMix.o2, 32);
    // A copy, never a link: the link belongs to the transmitter registry.
    expect(changed!.equipmentId, isNull);
    expect(used!.id, faber.id);
  });

  testWidgets('a picked cylinder stamps its passport id (#2650)', (
    tester,
  ) async {
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
    );
    await pick(tester, faber);
    expect(changed!.passportId, '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab');
  });

  testWidgets('a picked cylinder with no passport id clears one (#2650)', (
    tester,
  ) async {
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
      tank: const DiveTank(id: 'tank-1', passportId: 'p-old'),
    );
    await pick(tester, bare);
    expect(changed!.volume, 11.1);
    expect(changed!.passportId, isNull);
  });

  testWidgets('a cylinder with no fills keeps the tank mix', (tester) async {
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
    );
    await pick(tester, bare);

    expect(changed!.volume, 11.1);
    expect(changed!.workingPressure, 207);
    expect(changed!.gasMix.o2, 21);
  });

  testWidgets('a tank the dive computer recorded keeps its mix (#3021)', (
    tester,
  ) async {
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
      tank: const DiveTank(
        id: 'tank-1',
        gasMix: GasMix(o2: 28),
        computerId: 'dc1',
        sourceTankIndex: 0,
      ),
    );
    await pick(tester, faber);

    // The spec fills from the cylinder; the fill's EAN32 does not replace
    // the EAN28 the computer logged.
    expect(changed!.volume, 12);
    expect(changed!.gasMix.o2, 28);
  });

  testWidgets('a tank that already holds nitrox keeps it (#5509)', (
    tester,
  ) async {
    // The rental's last fill was air; the tank was logged on EAN28.
    await tester.runAsync(() async {
      final t = DateTime(2026, 11, 1);
      await CylinderFillRepository().create(
        CylinderFill(
          id: '',
          passportId: '2b7e4d10-3c5a-4f6b-9d8e-0a1b2c3d4e5f',
          equipmentId: bare.id,
          filledAt: t,
          o2Percent: 21,
          createdAt: t,
          updatedAt: t,
        ),
      );
    });
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
      tank: const DiveTank(id: 'tank-1', gasMix: GasMix(o2: 28)),
    );
    await pick(tester, bare);

    expect(changed!.volume, 11.1);
    expect((changed!.gasMix.o2, changed!.gasMix.he), (28.0, 0.0));
  });

  testWidgets('offers only the tank gear in use, and says what picking does', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      onChanged: (_) {},
      onOwnCylinderUsed: (_) async {},
    );
    await tester.tap(pickerButton);
    await tester.pumpAndSettle();

    expect(find.text(l10n.diveLog_tank_ownCylinderTitle), findsOneWidget);
    expect(find.text(l10n.diveLog_tank_ownCylinderHint), findsOneWidget);
    expect(find.text(faber.name), findsOneWidget);
    expect(find.text(bare.name), findsOneWidget);
    // Spare gear is not offered (#1803), nor is gear that is not a tank.
    expect(find.text(spare.name), findsNothing);
    expect(find.text(regulator.name), findsNothing);
  });

  // Shared gear is usable on a dive (#2046), so a cylinder another diver
  // shared is offered, marked with its owner as the gear list marks it.
  testWidgets('a shared cylinder is offered with its owner', (tester) async {
    final shared = faber.copyWith(
      id: 'eq-shared',
      name: 'Sam 15',
      diverId: 'diver-2',
    );
    await pump(
      tester,
      onChanged: (_) {},
      onOwnCylinderUsed: (_) async {},
      gear: [bare, shared],
      extra: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        hasMultipleDiversProvider.overrideWithValue(true),
        diverNamesByIdProvider.overrideWith(
          (ref) async => {'diver-1': 'Alex', 'diver-2': 'Sam'},
        ),
      ],
    );
    await tester.tap(pickerButton);
    await tester.pumpAndSettle();
    // The owner's shared gear is a folded group of its own (#3364).
    await openFoldedGroups(tester);

    Finder tileOf(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(ListTile));
    final sharedTile = tileOf('Sam 15');
    expect(
      find.descendant(
        of: sharedTile,
        matching: find.byType(EquipmentOwnerChip),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tileOf(bare.name),
        matching: find.byType(EquipmentOwnerChip),
      ),
      findsNothing,
    );
  });

  testWidgets('no picker when the diver owns no cylinder', (tester) async {
    await pump(
      tester,
      onChanged: (_) {},
      onOwnCylinderUsed: (_) async {},
      gear: [regulator, spare],
    );
    expect(pickerButton, findsNothing);
  });

  testWidgets('no picker when the host does not record gear', (tester) async {
    await pump(tester, onChanged: (_) {});
    expect(pickerButton, findsNothing);
  });

  testWidgets('a failing gear add is reported, not left unhandled', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      onChanged: (_) {},
      onOwnCylinderUsed: (_) async => throw StateError('gear add failed'),
    );
    await pick(tester, faber);
    expect(find.text(l10n.diveLog_tank_ownCylinderFailed), findsOneWidget);
  });

  testWidgets('a cylinder marked for suit inflation sets the role (#4243)', (
    tester,
  ) async {
    final argon = await EquipmentRepository().createEquipment(
      const EquipmentItem(
        id: '',
        name: 'Argon 0.85',
        type: EquipmentType.tank,
        attributes: [
          EquipmentAttribute(
            id: '',
            equipmentId: '',
            key: EquipmentAttrKeys.volumeL,
            valueNum: 0.85,
          ),
          EquipmentAttribute(
            id: '',
            equipmentId: '',
            key: EquipmentAttrKeys.cylinderUse,
            valueText: 'suit_inflation',
          ),
        ],
      ),
    );
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
      gear: [faber, argon],
    );
    await pick(tester, argon);

    expect(changed!.role, TankRole.suitInflation);
    // A small bottle keeps its two decimals (#4243): 0.85 L, not 0.8 L.
    expect(changed!.volume, 0.85);
  });

  testWidgets('a small bottle opens and saves at two decimals (#4243)', (
    tester,
  ) async {
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      tank: const DiveTank(id: 'tank-1', volume: 0.85, workingPressure: 200),
    );

    expect(find.widgetWithText(TextFormField, '0.85'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '0.85'), '0.4');
    await tester.pumpAndSettle();
    expect(changed!.volume, 0.4);
  });

  testWidgets('an unmarked cylinder leaves the role alone', (tester) async {
    DiveTank? changed;
    await pump(
      tester,
      onChanged: (t) => changed = t,
      onOwnCylinderUsed: (_) async {},
      tank: const DiveTank(id: 'tank-1', role: TankRole.stage),
    );
    await pick(tester, faber);

    expect(changed!.role, TankRole.stage);
  });
}
