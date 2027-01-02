import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/buoyancy_twin.dart';
import 'package:submersion/core/buoyancy/weight_observation.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/weight_planner/presentation/pages/weight_planner_page.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';

import '../../../helpers/folded_groups.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../../../helpers/test_database.dart';

/// Serves the parts an assembly expansion asks for from a fixed catalog,
/// so the page test needs no equipment rows in the database.
class _CatalogEquipmentRepository extends EquipmentRepository {
  _CatalogEquipmentRepository(this.catalog);

  final List<EquipmentItem> catalog;

  @override
  Future<List<EquipmentItem>> getEquipmentByIds(List<String> ids) async => [
    for (final item in catalog)
      if (ids.contains(item.id)) item,
  ];
}

void main() {
  const suitItem = EquipmentItem(
    id: 'suit',
    name: '5mm Suit',
    type: EquipmentType.wetsuit,
  );
  const bcdItem = EquipmentItem(
    id: 'bcd',
    name: 'Wing',
    type: EquipmentType.bcd,
  );

  final entry = DiverWeightEntry(
    id: 'w1',
    diverId: 'diver-1',
    measuredAt: DateTime(2026, 6, 1),
    weightKg: 80,
    createdAt: DateTime(2026, 6, 1),
    updatedAt: DateTime(2026, 6, 1),
  );

  final observations = [
    for (var i = 0; i < 12; i++)
      WeightObservation(
        diveId: 'd$i',
        diveDateTime: DateTime(2026, 6, 1).subtract(Duration(days: i)),
        waterType: WaterType.salt,
        carriedKg: 8.0,
        equipmentIds: const ['suit'],
        tanks: const [
          ObservedTank(
            presetName: 'al80',
            volumeL: 11.1,
            workingPressureBar: 207,
            material: TankMaterial.aluminum,
          ),
        ],
        feedback: 'correct',
      ),
  ];

  Future<void> pumpPage(
    WidgetTester tester, {
    List<dynamic> extraOverrides = const [],
    DiverWeightEntry? latestWeight,
    Future<DiverWeightEntry?>? latestWeightFuture,
    double? latestHeight,
    Future<double?>? latestHeightFuture,
    double? latestBodyFat,
    DiverBodyProfile bodyProfile = (sex: null, ageYears: null),
    AppSettings? settings,
    bool settle = true,
    Widget child = const WeightPlannerPage(),
  }) async {
    final base = await getBaseOverrides(
      tankPresets: [
        TankPresetEntity.fromBuiltIn(TankPresets.al80),
        TankPresetEntity.fromBuiltIn(TankPresets.steel12),
      ],
      settingsNotifier: settings == null
          ? null
          : MockSettingsNotifier(settings),
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          weightObservationsProvider.overrideWith((ref) async => observations),
          allEquipmentProvider.overrideWith(
            (ref) async => const [suitItem, bcdItem],
          ),

          activeEquipmentProvider.overrideWith(
            (ref) async => const [suitItem, bcdItem],
          ),
          latestDiverWeightProvider.overrideWith(
            (ref) async => latestWeightFuture == null
                ? (latestWeight ?? entry)
                : await latestWeightFuture,
          ),
          latestDiverHeightProvider.overrideWith(
            (ref) async => latestHeightFuture == null
                ? latestHeight
                : await latestHeightFuture,
          ),
          latestDiverBodyFatProvider.overrideWith((ref) async => latestBodyFat),
          diverBodyProfileProvider.overrideWith((ref) async => bodyProfile),
          ...extraOverrides,
        ],
        child: child,
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // A deliberately pending provider leaves the prediction card showing a
      // spinner, which never settles; pump enough frames for the providers
      // that do resolve to deliver.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }
  }

  String? predictedText(WidgetTester tester) {
    final finder = find.byType(WeightPlannerPage);
    expect(finder, findsOneWidget);
    // The big total is the only displaySmall text on the page.
    for (final widget in tester.widgetList<Text>(find.byType(Text))) {
      if (widget.style?.fontWeight == FontWeight.bold &&
          (widget.data?.contains('kg') ?? false)) {
        return widget.data;
      }
    }
    return null;
  }

  testWidgets('renders a prediction with confidence line', (tester) async {
    await pumpPage(tester);
    expect(predictedText(tester), isNotNull);
    expect(find.textContaining('Based on 12 logged dives'), findsOneWidget);
  });

  testWidgets(
    'opening on a warm model shows no change the diver did not make',
    (tester) async {
      // The model already fitted (the dive page's buoyancy card keeps it), so
      // the first cylinder the editor seeds is weighed at once.
      await pumpPage(
        tester,
        child: Consumer(
          builder: (context, ref, _) =>
              ref.watch(weightCalibrationProvider).hasValue
              ? const WeightPlannerPage()
              : const SizedBox.shrink(),
        ),
      );
      expect(find.byType(WeightPlannerPage), findsOneWidget);
      expect(find.textContaining('vs previous rig'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('adding gear through the picker changes the prediction', (
    tester,
  ) async {
    await pumpPage(tester);
    final before = predictedText(tester);

    await tester.tap(find.text('Add gear'));
    await tester.pumpAndSettle();
    // The picker opens with its groups folded (#3364).
    await openFoldedGroups(tester);
    await tester.tap(find.text('5mm Suit').last);
    await tester.pumpAndSettle();

    expect(find.byType(InputChip), findsOneWidget);
    final after = predictedText(tester);
    expect(after, isNot(before));

    // Let the 4-second delta chip timer elapse.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an assembly folds its parts into one chip and leaves with '
      'them', (tester) async {
    // The wing is an assembly whose one part is the suit (issue #1487).
    final t0 = DateTime(2026, 1, 1);
    final index = ComponentsIndex.fromRows([
      EquipmentComponent(
        id: 'c1',
        parentEquipmentId: 'bcd',
        componentEquipmentId: 'suit',
        sortOrder: 0,
        createdAt: t0,
        updatedAt: t0,
      ),
    ]);
    await pumpPage(
      tester,
      extraOverrides: [
        equipmentComponentsIndexProvider.overrideWith((ref) async => index),
        equipmentRepositoryProvider.overrideWithValue(
          _CatalogEquipmentRepository(const [suitItem, bcdItem]),
        ),
      ],
    );

    await tester.tap(find.text('Add gear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wing').last);
    await tester.pumpAndSettle();

    // One chip carrying the part count; the part has no chip of its own.
    expect(find.text('Wing (+1)'), findsOneWidget);
    expect(find.byType(InputChip), findsOneWidget);
    expect(find.text('5mm Suit'), findsNothing);

    // Deleting the assembly takes its part with it.
    await tester.tap(
      find.descendant(of: find.byType(InputChip), matching: find.byType(Icon)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);

    // Let the 4-second delta chip timer elapse.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('water switch and tank add/remove/change update the '
      'prediction', (tester) async {
    await pumpPage(tester);
    final salt = predictedText(tester);

    await tester.tap(find.text('Fresh Water'));
    await tester.pumpAndSettle();
    expect(predictedText(tester), isNot(salt));
    await tester.pump(const Duration(seconds: 5));

    // Add a second tank, swap it to steel, then remove it.
    await tester.tap(find.text('Add cylinder'));
    await tester.pumpAndSettle();
    expect(
      find.byType(DropdownButtonFormField<TankPresetEntity>),
      findsNWidgets(2),
    );

    await tester.tap(
      find.byType(DropdownButtonFormField<TankPresetEntity>).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Steel 12L').last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));

    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(
      find.byType(DropdownButtonFormField<TankPresetEntity>),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('use set adds all set items as chips', (tester) async {
    final set = EquipmentSet(
      id: 'set-1',
      name: 'Tropical rig',
      description: '',
      equipmentIds: const ['suit', 'bcd'],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );
    await pumpPage(
      tester,
      extraOverrides: [
        equipmentSetsProvider.overrideWith((ref) async => [set]),
        equipmentSetWithItemsProvider('set-1').overrideWith(
          (ref) async => set.copyWith(items: const [suitItem, bcdItem]),
        ),
      ],
    );

    await tester.tap(find.text('Use set'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tropical rig'));
    await tester.pumpAndSettle();

    expect(find.byType(InputChip), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('save-to-profile writes a new weight entry', (tester) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver-1', 'Eric', 1000, 1000)",
    );

    await pumpPage(
      tester,
      latestWeight: null,
      extraOverrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
      ],
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Body Weight (optional)'),
      '85',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save weight to profile'));
    await tester.pumpAndSettle();

    final entries = await DiverWeightEntryRepository().getEntriesForDiver(
      'diver-1',
    );
    expect(entries.single.weightKg, 85.0);
    final measuredAt = entries.single.measuredAt;
    expect(measuredAt, DateUtils.dateOnly(measuredAt));
  });

  testWidgets('a failed save to the profile says so', (tester) async {
    await pumpPage(
      tester,
      latestWeight: null,
      extraOverrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        diverWeightEntryRepositoryProvider.overrideWithValue(
          _FailingWeightEntries(),
        ),
      ],
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Body Weight (optional)'),
      '85',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save weight to profile'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining("Couldn't save"), findsOneWidget);
  });

  testWidgets('an unreadable body weight says why (#1900)', (tester) async {
    await pumpPage(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Body Weight (optional)'),
      '8..5',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a valid number'), findsOneWidget);
  });

  testWidgets('a negative body weight is flagged and never offered for '
      'saving (#1900 review)', (tester) async {
    await pumpPage(tester, latestWeight: null);

    await tester.enterText(
      find.widgetWithText(TextField, 'Body Weight (optional)'),
      '-85',
    );
    await tester.pumpAndSettle();

    expect(find.text('Enter 0 or more'), findsOneWidget);
    // The field refuses it, so the prediction and the profile must too.
    expect(find.byTooltip('Save weight to profile'), findsNothing);
  });

  testWidgets('through-the-dive panel renders swing and ditchable rows', (
    tester,
  ) async {
    await pumpPage(tester);
    // The default rig seeds a tank, so the panel is present.
    await tester.scrollUntilVisible(
      find.text('Through the dive'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Buoyancy swing'), findsOneWidget);
    expect(find.text('Min ditchable weight'), findsOneWidget);
  });

  testWidgets('adjusting max depth keeps the panel live', (tester) async {
    await pumpPage(tester);
    await tester.scrollUntilVisible(
      find.text('Through the dive'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Max Depth'), findsOneWidget);
    final slider = find.byType(Slider).first;
    await tester.drag(slider, const Offset(80, 0));
    await tester.pumpAndSettle();
    // Panel still renders its summary after the depth change.
    expect(find.text('Buoyancy swing'), findsOneWidget);
  });

  group('squareDiveProfile', () {
    void expectStrictlyIncreasing(List<TwinProfileSample> profile) {
      for (var i = 1; i < profile.length; i++) {
        expect(
          profile[i].timestamp,
          greaterThan(profile[i - 1].timestamp),
          reason: 'sample $i duplicates or reverses the previous timestamp',
        );
      }
    }

    test('has strictly increasing timestamps at the 5 m slider minimum', () {
      // At 5 m the ascent-to-5 m leg is zero-length; the transition sample
      // must be skipped so it does not duplicate the bottom-end timestamp.
      expectStrictlyIncreasing(
        squareDiveProfile(maxDepthM: 5, bottomMinutes: 45),
      );
    });

    test('has strictly increasing timestamps for a typical dive', () {
      final profile = squareDiveProfile(maxDepthM: 30, bottomMinutes: 20);
      expectStrictlyIncreasing(profile);
      final deepest = profile
          .map((s) => s.depthM)
          .reduce((a, b) => a > b ? a : b);
      expect(deepest, 30);
    });
  });

  group('body fat (issue #4525)', () {
    Finder bodyFatField() => find.widgetWithText(TextField, 'Body fat (%)');

    testWidgets('a typed body fat changes the prediction and the breakdown '
        'says it was measured', (tester) async {
      await pumpPage(tester, latestHeight: 165.0);
      final before = predictedText(tester);

      await tester.enterText(bodyFatField(), '15');
      await tester.pumpAndSettle();
      expect(predictedText(tester), isNot(before));

      // Typing in the lower field scrolled the prediction card away.
      await tester.ensureVisible(find.text('How this was calculated'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('How this was calculated'));
      await tester.pumpAndSettle();
      expect(find.text('Body fat (measured)'), findsOneWidget);
      expect(find.textContaining('estimated from BMI'), findsNothing);
    });

    testWidgets('the profile body fat prefills the field', (tester) async {
      await pumpPage(tester, latestBodyFat: 22.5);
      expect(tester.widget<TextField>(bodyFatField()).controller?.text, '22.5');
      expect(find.byTooltip('Save weight to profile'), findsNothing);
    });

    testWidgets('a body fat outside 3 to 60 says why and is not used', (
      tester,
    ) async {
      await pumpPage(tester, latestHeight: 165.0);
      final before = predictedText(tester);

      await tester.enterText(bodyFatField(), '75');
      await tester.pumpAndSettle();

      expect(find.text('Enter a value from 3 to 60'), findsOneWidget);
      expect(predictedText(tester), before);
      expect(find.byTooltip('Save weight to profile'), findsNothing);
    });

    testWidgets('the estimate shows under the field when the profile knows '
        'sex and age', (tester) async {
      await pumpPage(
        tester,
        latestHeight: 175.0,
        bodyProfile: (sex: DiverSex.male, ageYears: 40),
      );
      // 80 kg at 175 cm: 1.20 * 26.12 + 0.23 * 40 - 10.8 - 5.4 = 24.3
      expect(find.text('Estimated: about 24%'), findsOneWidget);
    });

    // Cleared, the field falls back to the body fat on the profile, not to
    // the estimate, so the estimate is not offered as what a blank means.
    testWidgets('clearing a field the profile filled hides the estimate', (
      tester,
    ) async {
      await pumpPage(
        tester,
        latestHeight: 175.0,
        latestBodyFat: 22.5,
        bodyProfile: (sex: DiverSex.male, ageYears: 40),
      );
      expect(find.text('Estimated: about 24%'), findsOneWidget);

      await tester.enterText(bodyFatField(), '');
      await tester.pumpAndSettle();
      expect(find.textContaining('Estimated: about'), findsNothing);
    });

    testWidgets('no estimate shows without sex and age', (tester) async {
      await pumpPage(tester, latestHeight: 175.0);
      expect(find.textContaining('Estimated: about'), findsNothing);
    });

    testWidgets('saving to the profile stores the typed body fat', (
      tester,
    ) async {
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      await DatabaseService.instance.database.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('diver-1', 'Eric', 1000, 1000)",
      );
      await pumpPage(
        tester,
        extraOverrides: [
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => 'diver-1',
          ),
        ],
      );
      expect(find.byTooltip('Save weight to profile'), findsNothing);

      await tester.enterText(bodyFatField(), '18');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save weight to profile'));
      await tester.pumpAndSettle();

      final entries = await DiverWeightEntryRepository().getEntriesForDiver(
        'diver-1',
      );
      expect(entries.single.weightKg, 80.0);
      expect(entries.single.bodyFatPercent, 18.0);
    });
  });

  group('BMI factor', () {
    Future<void> pumpWithHeight(WidgetTester tester) =>
        pumpPage(tester, latestHeight: 165.0);

    testWidgets('profile height prefills the field and adds a body '
        'composition term', (tester) async {
      await pumpWithHeight(tester);
      final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Height (optional)'),
      );
      expect(field.controller?.text, '165');
      // 80 kg at 165 cm.
      expect(find.textContaining('BMI 29.4'), findsOneWidget);

      await tester.tap(find.text('How this was calculated'));
      await tester.pumpAndSettle();
      expect(
        find.text('Body composition (estimated from BMI)'),
        findsOneWidget,
      );
    });

    testWidgets('a different height changes the prediction', (tester) async {
      await pumpWithHeight(tester);
      final before = predictedText(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'Height (optional)'),
        '190',
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('BMI 22.2'), findsOneWidget);
      expect(predictedText(tester), isNot(before));
    });

    testWidgets('imperial depth units split the height into feet and '
        'inches', (tester) async {
      await pumpPage(
        tester,
        settings: const AppSettings(depthUnit: DepthUnit.feet),
        latestHeight: 165.0,
      );
      String? text(String label) => tester
          .widget<TextField>(find.widgetWithText(TextField, label))
          .controller
          ?.text;
      // 165 cm is 65 inches: 5 ft 5 in. The whole-inch seed reads back as
      // 165.1 cm, so the BMI lands a tenth lower than the metric case.
      expect(text('Height (ft)'), '5');
      expect(text('Inches'), '5');
      expect(find.textContaining('BMI 29.3'), findsOneWidget);
    });

    testWidgets('an implausible height is ignored, not offered for saving', (
      tester,
    ) async {
      await pumpPage(tester);
      // An inches-only imperial entry would read as ~13 cm; the metric field
      // exercises the same guard.
      await tester.enterText(
        find.widgetWithText(TextField, 'Height (optional)'),
        '13',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('BMI '), findsNothing);
      expect(find.byTooltip('Save weight to profile'), findsNothing);
    });

    testWidgets('a height that differs from the profile offers the save '
        'action', (tester) async {
      await pumpPage(tester);
      expect(find.byTooltip('Save weight to profile'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextField, 'Height (optional)'),
        '170',
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save weight to profile'), findsOneWidget);
    });

    testWidgets('a late profile height does not overwrite what the diver '
        'has already typed', (tester) async {
      final pending = Completer<double?>();
      await pumpPage(tester, latestHeightFuture: pending.future, settle: false);

      // The diver types before the profile height arrives. The prediction
      // card still shows its spinner, so settle is not available yet.
      await tester.enterText(
        find.widgetWithText(TextField, 'Height (optional)'),
        '190',
      );
      await tester.pump();
      expect(find.textContaining('BMI 22.2'), findsOneWidget);

      pending.complete(165.0);
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Height (optional)'),
      );
      expect(field.controller?.text, '190');
      expect(find.textContaining('BMI 22.2'), findsOneWidget);
    });

    testWidgets('a late profile body weight does not overwrite what the '
        'diver has already typed', (tester) async {
      final pending = Completer<DiverWeightEntry?>();
      await pumpPage(
        tester,
        latestWeightFuture: pending.future,
        latestHeight: 180.0,
        settle: false,
      );

      // The diver types before the profile weight arrives.
      await tester.enterText(
        find.widgetWithText(TextField, 'Body Weight (optional)'),
        '70',
      );
      await tester.pump();
      // 70 kg at 180 cm.
      expect(find.textContaining('BMI 21.6'), findsOneWidget);

      pending.complete(entry);
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Body Weight (optional)'),
      );
      expect(field.controller?.text, '70');
      expect(find.textContaining('BMI 21.6'), findsOneWidget);
    });

    testWidgets('save-to-profile stores the entered height', (tester) async {
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      final db = DatabaseService.instance.database;
      await db.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('diver-1', 'Eric', 1000, 1000)",
      );

      await pumpPage(
        tester,
        latestWeight: null,
        extraOverrides: [
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => 'diver-1',
          ),
        ],
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Body Weight (optional)'),
        '85',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Height (optional)'),
        '170',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save weight to profile'));
      await tester.pumpAndSettle();

      final entries = await DiverWeightEntryRepository().getEntriesForDiver(
        'diver-1',
      );
      expect(entries.single.weightKg, 85.0);
      expect(entries.single.heightCm, 170.0);
    });
  });
}

/// A profile store whose writes fail, as a locked database's do.
class _FailingWeightEntries extends DiverWeightEntryRepository {
  @override
  Future<DiverWeightEntry> createEntry(DiverWeightEntry entry) async =>
      throw StateError('database is locked');
}
