import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, CoursesCompanion, DiversCompanion;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/visibility_input_mode_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visibility_input/visibility_entry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_collection_mode_selector.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/shared/bulk_edit/bulk_membership_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_tank_specs_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_editor.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/role_sheet.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import '../../../../helpers/picker_row_tester.dart';

void main() {
  group('BulkDiveEditPage', () {
    late DiveRepository repository;
    late AppDatabase db;

    setUp(() async {
      db = await setUpTestDatabase();
      repository = DiveRepository();
    });

    tearDown(() async {
      await tearDownTestDatabase();
    });

    List<dynamic> buildOverrides(List<dynamic> base) {
      return [
        ...base,
        diveRepositoryProvider.overrideWithValue(repository),
        diveListNotifierProvider.overrideWith((ref) {
          return DiveListNotifier(repository, ref);
        }),
        customTankPresetsProvider.overrideWith((ref) async => []),
      ];
    }

    Future<void> pumpBulk(WidgetTester tester) async {
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: const MaterialApp(
            // Pinned: an unpinned MaterialApp resolves against the HOST
            // machine's locales, so English string assertions fail on a
            // non-English dev machine.
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: ['d1', 'd2'], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders gated Logistics + Notes fields', (tester) async {
      await pumpBulk(tester);

      // 8 Logistics (operator, boat, captain, #3229; site, #3657)
      // + 12 Conditions (surface conditions, #3229; exposure protection,
      // #5144; water temperature, #5888) + 8 Weather (weather conditions,
      // #5578; air temperature, #5888) + 6 Rebreather + 1 Buddies (my role,
      // #1220) + 1 Notes + 2 statistics-exclusion gates (#526, #1272)
      // + cost and its currency (#5286) = 40.
      // (dive type moved from a scalar gate to the collection lane, #414,
      // and so did course, #2515)
      expect(find.byType(BulkFieldGate), findsNWidgets(40));
      // Courses moved to the membership editors (#2515).
      expect(find.text('Training Courses'), findsOneWidget);
      expect(find.text('Favorite'), findsOneWidget);
      expect(find.text('Exclude from statistics'), findsOneWidget);
      expect(find.text('Exclude from gas statistics'), findsOneWidget);
      // Only the 3 owned collections (weights, tanks, sightings) still use a
      // mode selector; the 5 reference collections (tags, diveTypes,
      // courses (#2515), equipment, buddies) use the tri-state membership
      // editor.
      expect(find.byType(BulkCollectionModeSelector), findsNWidgets(3));
      expect(find.byType(BulkMembershipEditor), findsNWidgets(5));
    });

    testWidgets('equipment membership reflects current gear and a toggle', (
      tester,
    ) async {
      const reg = EquipmentItem(
        id: 'e1',
        name: 'Apeks XTX50',
        type: EquipmentType.regulator,
      );
      await EquipmentRepository().createEquipment(reg);
      await repository.createDive(
        Dive(
          id: 'd1',
          dateTime: DateTime(2026, 1, 1),
          notes: '',
          gear: looseGear(const [reg]),
        ),
      );
      await repository.createDive(
        Dive(id: 'd2', dateTime: DateTime(2026, 1, 1), notes: ''),
      );

      await pumpBulk(tester);

      // e1 is on 1 of the 2 selected dives.
      expect(find.text('Apeks XTX50'), findsOneWidget);
      expect(find.text('on 1 of 2'), findsOneWidget);

      // Toggling a "some" item to on flips its subtitle to "adding to all 2".
      final toggle = find.byKey(const ValueKey('membership-toggle-e1'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('adding to all 2'), findsOneWidget);
    });

    testWidgets(
      'bulk-adding a buddy with a picked role persists that role, not the '
      'default',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final buddy = await BuddyRepository().createBuddy(
          Buddy(
            id: '',
            name: 'Casey Diver',
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        );
        final d1 = await repository.createDive(
          createTestDiveWithBottomTime().copyWith(id: 'buddy-role-1'),
        );
        final overrides = await getBaseOverrides();
        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(overrides).cast(),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final buddiesSection = find.ancestor(
          of: find.text('Buddies'),
          matching: find.byType(BulkMembershipEditor),
        );
        final addToBuddies = find.descendant(
          of: buddiesSection,
          matching: find.byIcon(Icons.add),
        );
        await tester.ensureVisible(addToBuddies);
        await tester.tap(addToBuddies);
        await tester.pumpAndSettle();

        // Open the BuddyPicker's own selection sheet (inside the dialog).
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byIcon(Icons.add),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(buddy.name));
        await tester.pumpAndSettle();

        // Role selector: pick Instructor instead of the default Buddy role.
        await pickOnlyRole(tester, 'Instructor');

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        // Confirm the add in the outer bulk-edit dialog.
        await tester.tap(find.widgetWithText(FilledButton, 'Add').last);
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();

        final saved = await BuddyRepository().getBuddiesForDive(d1.id);
        expect(saved, hasLength(1));
        expect(saved.single.primaryRole.id, DiveRole.instructorId);
      },
    );

    testWidgets('the My role gate applies the picked role to every dive', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'my-role-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'my-role-2'),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final roleGate = find.ancestor(
        of: find.text('My role'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(roleGate);
      await tester.tap(
        find.descendant(of: roleGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();

      // Open the role selector from the picker row and choose Instructor.
      await tester.tap(
        find.descendant(of: roleGate, matching: find.byType(FormRow)),
      );
      await tester.pumpAndSettle();
      await pickOnlyRole(tester, 'Instructor');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(
        (await repository.getDiveById(d1.id))!.diverRoleIds.firstOrNull,
        DiveRole.instructorId,
      );
      expect(
        (await repository.getDiveById(d2.id))!.diverRoleIds.firstOrNull,
        DiveRole.instructorId,
      );
    });

    testWidgets('a bulk band pick writes its range to every dive and is '
        'remembered for the next new dive (issue #3226)', (tester) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'vis-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'vis-2'),
      );
      final overrides = await getBaseOverrides();
      final container = ProviderContainer(
        overrides: buildOverrides(overrides).cast(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gate = find.ancestor(
        of: find.text('Visibility'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(gate);
      await tester.tap(
        find.descendant(of: gate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: gate, matching: find.text('Range')));
      await tester.pumpAndSettle();
      await pickFromRow(
        tester,
        find.byType(EnumPickerRow<VisibilityBand>),
        'Good',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      // Default (tropical) scale: Good is 15-30 m.
      for (final id in [d1.id, d2.id]) {
        final dive = (await repository.getDiveById(id))!;
        expect(dive.visibilityMinMeters, 15, reason: id);
        expect(dive.visibilityMaxMeters, 30, reason: id);
        expect(dive.visibilityMeters, isNull, reason: id);
      }
      expect(
        container.read(visibilityInputModeProvider),
        VisibilityInputMode.range,
      );
    });

    testWidgets('a band picked across lake and sea dives names only the band '
        'and saves each its own range (issue #5212)', (tester) async {
      final lake = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'vis-lake',
          waterType: WaterType.fresh,
        ),
      );
      final sea = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'vis-sea',
          waterType: WaterType.salt,
        ),
      );
      final overrides = await getBaseOverrides(
        settingsNotifier: MockSettingsNotifier(
          const AppSettings(
            visibilityScaleFreshPreset: VisibilityScalePreset.coldWater,
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(
                diveIds: [lake.id, sea.id],
                embedded: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gate = find.ancestor(
        of: find.text('Visibility'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(gate);
      await tester.tap(
        find.descendant(of: gate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: gate, matching: find.text('Range')));
      await tester.pumpAndSettle();
      await pickFromRow(
        tester,
        find.byType(EnumPickerRow<VisibilityBand>),
        'Good',
      );
      await tester.pumpAndSettle();

      // No one range fits both dives, so none is shown.
      expect(find.textContaining('15-30'), findsNothing);
      expect(find.textContaining('6-12'), findsNothing);

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final lakeAfter = (await repository.getDiveById(lake.id))!;
      expect(lakeAfter.visibilityMinMeters, 6);
      expect(lakeAfter.visibilityMaxMeters, 12);
      final seaAfter = (await repository.getDiveById(sea.id))!;
      expect(seaAfter.visibilityMinMeters, 15);
      expect(seaAfter.visibilityMaxMeters, 30);
    });

    Future<Course> insertCourse() async {
      final now = DateTime.utc(2024, 3, 1);
      final ms = now.millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: const Value('course-diver'),
              name: const Value('Course Diver'),
              createdAt: Value(ms),
              updatedAt: Value(ms),
            ),
          );
      await db
          .into(db.courses)
          .insert(
            CoursesCompanion(
              id: const Value('aow'),
              diverId: const Value('course-diver'),
              name: const Value('Advanced Open Water'),
              agency: Value(CertificationAgency.padi.name),
              startDate: Value(ms),
              createdAt: Value(ms),
              updatedAt: Value(ms),
            ),
          );
      return Course(
        id: 'aow',
        diverId: 'course-diver',
        name: 'Advanced Open Water',
        agency: CertificationAgency.padi.name,
        startDate: now,
        createdAt: now,
        updatedAt: now,
      );
    }

    Future<void> pumpBulkDives(
      WidgetTester tester,
      List<String> ids, {
      List<Course> courses = const [],
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...buildOverrides(overrides),
            courseListNotifierProvider.overrideWith(
              (ref) => _FixedCourseListNotifier(courses),
            ),
          ].cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: ids, embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder myRoleGate() => find.ancestor(
      of: find.text('My role'),
      matching: find.byType(BulkFieldGate),
    );

    testWidgets('the My role gate replaces the set on every dive (#1221)', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'my-roles-1',
          diverRoleIds: const [DiveRole.instructorId],
        ),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'my-roles-2'),
      );
      await pumpBulkDives(tester, [d1.id, d2.id]);

      await tester.ensureVisible(myRoleGate());
      await tester.tap(
        find.descendant(of: myRoleGate(), matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: myRoleGate(), matching: find.byType(FormRow)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Divemaster'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Dive Guide'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      for (final id in [d1.id, d2.id]) {
        expect((await repository.getDiveById(id))!.diverRoleIds, [
          DiveRole.diveGuideId,
          DiveRole.diveMasterId,
        ]);
      }
    });

    testWidgets('My role reads Mixed when the dives\' sets differ (#1221)', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'mixed-roles-1',
          diverRoleIds: const [DiveRole.instructorId],
        ),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'mixed-roles-2',
          diverRoleIds: const [DiveRole.diveGuideId, DiveRole.diveMasterId],
        ),
      );
      await pumpBulkDives(tester, [d1.id, d2.id]);

      await tester.ensureVisible(myRoleGate());
      expect(
        find.descendant(of: myRoleGate(), matching: find.text('Mixed')),
        findsOneWidget,
      );
    });

    Future<List<String>> sharedPair(WidgetTester tester) async {
      final ids = <String>[];
      for (final id in ['seed-roles-1', 'seed-roles-2']) {
        ids.add(
          (await repository.createDive(
            createTestDiveWithBottomTime().copyWith(
              id: id,
              diverRoleIds: const [DiveRole.diveGuideId, DiveRole.diveMasterId],
            ),
          )).id,
        );
      }
      await pumpBulkDives(tester, ids);
      await tester.ensureVisible(myRoleGate());
      await tester.tap(
        find.descendant(of: myRoleGate(), matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      return ids;
    }

    Future<void> saveBulk(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
    }

    Future<Course> insertRescueCourse() async {
      final now = DateTime.utc(2024, 4, 1);
      await db
          .into(db.courses)
          .insert(
            CoursesCompanion(
              id: const Value('rescue'),
              diverId: const Value('course-diver'),
              name: const Value('Rescue Diver'),
              agency: Value(CertificationAgency.padi.name),
              startDate: Value(now.millisecondsSinceEpoch),
              createdAt: Value(now.millisecondsSinceEpoch),
              updatedAt: Value(now.millisecondsSinceEpoch),
            ),
          );
      return Course(
        id: 'rescue',
        diverId: 'course-diver',
        name: 'Rescue Diver',
        agency: CertificationAgency.padi.name,
        startDate: now,
        createdAt: now,
        updatedAt: now,
      );
    }

    Finder courseEditor() => find.ancestor(
      of: find.text('Training Courses'),
      matching: find.byType(BulkMembershipEditor),
    );

    Future<Set<String>> coursesOf(String id) async =>
        (await repository.getDiveById(id))!.courseIds.toSet();

    testWidgets('adding a course keeps every dive other courses (#2515)', (
      tester,
    ) async {
      final aow = await insertCourse();
      final rescue = await insertRescueCourse();
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'course-add-1',
          courseIds: ['rescue'],
        ),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'course-add-2'),
      );
      await pumpBulkDives(tester, [d1.id, d2.id], courses: [aow, rescue]);

      final add = find.descendant(
        of: courseEditor(),
        matching: find.widgetWithText(TextButton, 'Add'),
      );
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Advanced Open Water'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await saveBulk(tester);

      expect(await coursesOf(d1.id), {'rescue', 'aow'});
      expect(await coursesOf(d2.id), {'aow'});
    });

    testWidgets('removing a course leaves the dive other courses (#2515)', (
      tester,
    ) async {
      final aow = await insertCourse();
      final rescue = await insertRescueCourse();
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'course-drop-1',
          courseIds: ['aow', 'rescue'],
        ),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'course-drop-2',
          courseIds: ['aow'],
        ),
      );
      await pumpBulkDives(tester, [d1.id, d2.id], courses: [aow, rescue]);

      final toggle = find.byKey(const ValueKey('membership-toggle-aow'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await saveBulk(tester);

      expect(await coursesOf(d1.id), {'rescue'});
      expect(await coursesOf(d2.id), isEmpty);
    });

    testWidgets('an untouched course list leaves existing links alone', (
      tester,
    ) async {
      final course = await insertCourse();
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'course-keep-1',
          courseIds: ['aow'],
        ),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'course-keep-2'),
      );
      await pumpBulkDives(tester, [d1.id, d2.id], courses: [course]);

      final favoriteGate = find.ancestor(
        of: find.text('Favorite'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(favoriteGate);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: favoriteGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await saveBulk(tester);

      expect((await repository.getDiveById(d1.id))!.courseId, 'aow');
      expect((await repository.getDiveById(d2.id))!.courseId, isNull);
    });

    testWidgets('a shared role set is the starting value (#1221)', (
      tester,
    ) async {
      final ids = await sharedPair(tester);
      await tester.tap(
        find.descendant(of: myRoleGate(), matching: find.byType(FormRow)),
      );
      await tester.pumpAndSettle();
      // The picker opens with the shared set ticked; adding one keeps both.
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Instructor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      await saveBulk(tester);

      for (final id in ids) {
        expect((await repository.getDiveById(id))!.diverRoleIds, [
          DiveRole.diveGuideId,
          DiveRole.instructorId,
          DiveRole.diveMasterId,
        ]);
      }
    });

    testWidgets('enabling My role and saving keeps a shared set (#1221)', (
      tester,
    ) async {
      final ids = await sharedPair(tester);
      await saveBulk(tester);

      for (final id in ids) {
        expect((await repository.getDiveById(id))!.diverRoleIds, [
          DiveRole.diveGuideId,
          DiveRole.diveMasterId,
        ]);
      }
    });

    testWidgets('My role shows the set every dive shares (#1221)', (
      tester,
    ) async {
      final ids = <String>[];
      for (final id in ['shared-roles-1', 'shared-roles-2']) {
        ids.add(
          (await repository.createDive(
            createTestDiveWithBottomTime().copyWith(
              id: id,
              diverRoleIds: const [DiveRole.diveGuideId, DiveRole.diveMasterId],
            ),
          )).id,
        );
      }
      await pumpBulkDives(tester, ids);

      await tester.ensureVisible(myRoleGate());
      expect(
        find.descendant(
          of: myRoleGate(),
          matching: find.text('Dive Guide, Divemaster'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a buddy row shows its role and changes it on every link', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final buddy = await BuddyRepository().createBuddy(
        Buddy(
          id: '',
          name: 'Casey Diver',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'row-role-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'row-role-2'),
      );
      await BuddyRepository().bulkAddBuddies(
        [d1.id, d2.id],
        [
          BuddyWithRole(buddy: buddy, roles: [DiveRole.builtInBuddy()]),
        ],
      );

      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The row surfaces the role the buddy already carries on both dives.
      final roleButton = find.byKey(ValueKey('buddy-role-${buddy.id}'));
      await tester.ensureVisible(roleButton);
      expect(
        find.descendant(of: roleButton, matching: find.text('Buddy')),
        findsOneWidget,
      );

      await tester.tap(roleButton);
      await tester.pumpAndSettle();
      await pickOnlyRole(tester, 'Instructor');
      expect(
        find.descendant(of: roleButton, matching: find.text('Instructor')),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      for (final id in [d1.id, d2.id]) {
        final saved = await BuddyRepository().getBuddiesForDive(id);
        expect(saved.single.primaryRole.id, DiveRole.instructorId);
      }
    });

    testWidgets('changing the role of a buddy on some dives does not add '
        'them to the rest', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final buddy = await BuddyRepository().createBuddy(
        Buddy(
          id: '',
          name: 'Casey Diver',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'partial-role-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'partial-role-2'),
      );
      // Only d1 has the buddy.
      await BuddyRepository().bulkAddBuddies(
        [d1.id],
        [
          BuddyWithRole(buddy: buddy, roles: [DiveRole.builtInBuddy()]),
        ],
      );

      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final roleButton = find.byKey(ValueKey('buddy-role-${buddy.id}'));
      await tester.ensureVisible(roleButton);
      await tester.tap(roleButton);
      await tester.pumpAndSettle();
      await pickOnlyRole(tester, 'Instructor');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final onD1 = await BuddyRepository().getBuddiesForDive(d1.id);
      expect(onD1.single.primaryRole.id, DiveRole.instructorId);
      // The membership checkbox was left on "some", so d2 stays untouched.
      expect(await BuddyRepository().getBuddiesForDive(d2.id), isEmpty);
    });

    testWidgets('re-picking an already-present buddy with a new role rewrites '
        'that role (#700)', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final buddy = await BuddyRepository().createBuddy(
        Buddy(
          id: '',
          name: 'Casey Diver',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'repick-role-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'repick-role-2'),
      );
      // Both dives already carry the buddy as a plain Buddy.
      await BuddyRepository().bulkAddBuddies(
        [d1.id, d2.id],
        [
          BuddyWithRole(buddy: buddy, roles: [DiveRole.builtInBuddy()]),
        ],
      );

      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Go through Add and re-pick the buddy who is already on both dives,
      // this time as Instructor.
      final buddiesSection = find.ancestor(
        of: find.text('Buddies'),
        matching: find.byType(BulkMembershipEditor),
      );
      final addToBuddies = find.descendant(
        of: buddiesSection,
        matching: find.byIcon(Icons.add),
      );
      await tester.ensureVisible(addToBuddies);
      await tester.tap(addToBuddies);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(Icons.add),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(buddy.name).last);
      await tester.pumpAndSettle();

      await pickOnlyRole(tester, 'Instructor');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      // The existing links are re-roled in place, not duplicated.
      for (final id in [d1.id, d2.id]) {
        final saved = await BuddyRepository().getBuddiesForDive(id);
        expect(saved, hasLength(1));
        expect(saved.single.primaryRole.id, DiveRole.instructorId);
      }
    });

    testWidgets('toggling a gate enables its checkbox', (tester) async {
      await pumpBulk(tester);

      final firstCheckbox = find.byType(Checkbox).first;
      expect(tester.widget<Checkbox>(firstCheckbox).value, isFalse);
      await tester.tap(firstCheckbox);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(firstCheckbox).value, isTrue);
    });

    testWidgets('enabling Favorite and saving applies to all dives', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'bulk-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'bulk-2'),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable the Favorite gate, then flip its toggle on.
      final favoriteGate = find.ancestor(
        of: find.text('Favorite'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(favoriteGate);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: favoriteGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: favoriteGate, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();

      // Save, then confirm in the dialog.
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect((await repository.getDiveById(d1.id))!.isFavorite, isTrue);
      expect((await repository.getDiveById(d2.id))!.isFavorite, isTrue);
    });

    testWidgets('saving with nothing enabled shows a hint, no dialog', (
      tester,
    ) async {
      await pumpBulk(tester);

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // No confirm dialog (its Apply button is absent); a hint SnackBar shows.
      expect(find.text('Apply'), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('a membership toggle flows through the bulk apply to the DB', (
      tester,
    ) async {
      const reg = EquipmentItem(
        id: 'e1',
        name: 'Regulator',
        type: EquipmentType.regulator,
      );
      await EquipmentRepository().createEquipment(reg);
      final d1 = await repository.createDive(
        Dive(
          id: 'coll-1',
          dateTime: DateTime(2026, 1, 1),
          notes: '',
          gear: looseGear(const [reg]),
        ),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // e1 is on the (single) dive -> checked. Toggle it off -> remove op.
      final toggle = find.byKey(const ValueKey('membership-toggle-e1'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      // The apply path ran end-to-end: e1 was removed from the dive.
      expect(find.byType(SnackBar), findsOneWidget);
      expect((await repository.getDiveById(d1.id))!.equipment, isEmpty);
    });

    testWidgets('OC mode with a rebreather field enabled is blocked', (
      tester,
    ) async {
      await pumpBulk(tester);

      // Enable the Dive Mode gate (mode stays OC) and a Setpoint gate.
      final modeGate = find.ancestor(
        of: find.text('Dive Mode'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(find.text('Dive Mode'));
      await tester.tap(
        find.descendant(of: modeGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      final setpointGate = find.ancestor(
        of: find.text('Setpoint low'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(find.text('Setpoint low'));
      await tester.tap(
        find.descendant(of: setpointGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Blocked: no confirm dialog, a contradiction hint instead.
      expect(find.text('Apply'), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('numeric scalar fields convert and apply', (tester) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'num-1'),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable + fill several numeric fields (exercises the conversion paths).
      for (final field in const [
        ('Humidity', '60'),
        ('Swell Height', '1.5'),
        ('Altitude', '300'),
        ('Wind Speed', '10'),
        ('Setpoint low', '0.7'),
      ]) {
        final gate = find.ancestor(
          of: find.text(field.$1),
          matching: find.byType(BulkFieldGate),
        );
        await tester.ensureVisible(find.text(field.$1));
        await tester.tap(
          find.descendant(of: gate, matching: find.byType(Checkbox)),
        );
        await tester.pumpAndSettle();
        // Swell opens on its band chips; the number is under Precise
        // (issue #5197).
        if (field.$1 == 'Swell Height') {
          await tester.tap(
            find.descendant(of: gate, matching: find.text('Precise')),
          );
          await tester.pumpAndSettle();
        }
        await tester.enterText(
          find.descendant(of: gate, matching: find.byType(TextField)),
          field.$2,
        );
        await tester.pumpAndSettle();
      }

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect((await repository.getDiveById(d1.id))!.humidity, 60);
    });

    testWidgets('an unreadable bulk number blocks the save across every dive '
        '(#1900)', (tester) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'num-typo', humidity: 40),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Each rebreather number goes blank, readable, then mistyped; the
      // conditions numbers get a readable value; Surface Pressure a typo.
      for (final field in const [
        ('Setpoint low', '0.7', '0..7'),
        ('Setpoint high', '1.3', '1..3'),
        ('Setpoint deco', '1.6', '1..6'),
        ('Scrubber duration', '90', '9.5'),
        ('Humidity', '60', null),
        ('Swell Height', '1.5', null),
        ('Altitude', '300', null),
        ('Wind Speed', '10', null),
        ('Surface Pressure', '1013', '10..13'),
      ]) {
        final gate = find.ancestor(
          of: find.text(field.$1),
          matching: find.byType(BulkFieldGate),
        );
        await tester.ensureVisible(find.text(field.$1));
        await tester.tap(
          find.descendant(of: gate, matching: find.byType(Checkbox)),
        );
        await tester.pumpAndSettle();
        if (field.$1 == 'Swell Height') {
          await tester.tap(
            find.descendant(of: gate, matching: find.text('Precise')),
          );
          await tester.pumpAndSettle();
        }
        final input = find.descendant(
          of: gate,
          matching: find.byType(TextField),
        );
        await tester.enterText(input, '');
        await tester.enterText(input, field.$2);
        if (field.$3 != null) await tester.enterText(input, field.$3!);
        await tester.pumpAndSettle();
      }

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Enter a'), findsWidgets);
      expect(find.text('Apply'), findsNothing, reason: 'save was refused');
      expect((await repository.getDiveById(d1.id))!.humidity, 40);
    });

    testWidgets('a switched-off row with a typo does not block the save '
        '(#1900 review)', (tester) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'num-off', humidity: 40),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder gateOf(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byType(BulkFieldGate),
      );
      Future<void> toggle(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(
          find.descendant(of: gateOf(label), matching: find.byType(Checkbox)),
        );
        await tester.pumpAndSettle();
      }

      // A typo in a row the diver then switches off again.
      await toggle('Setpoint high');
      await tester.enterText(
        find.descendant(
          of: gateOf('Setpoint high'),
          matching: find.byType(TextField),
        ),
        '1..3',
      );
      await tester.pumpAndSettle();
      await toggle('Setpoint high');

      await toggle('Humidity');
      await tester.enterText(
        find.descendant(
          of: gateOf('Humidity'),
          matching: find.byType(TextField),
        ),
        '60',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect((await repository.getDiveById(d1.id))!.humidity, 60);
    });

    testWidgets('selecting every collection mode covers all op branches', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'all-1'),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Turn on "Add" for each of the six collections (reveals every editor
      // and exercises every _collectCollectionOps branch).
      final selectors = find.byType(BulkCollectionModeSelector);
      final count = tester.widgetList(selectors).length;
      for (var i = 0; i < count; i++) {
        final addChip = find.descendant(
          of: selectors.at(i),
          matching: find.widgetWithText(ChoiceChip, 'Add'),
        );
        await tester.ensureVisible(addChip);
        await tester.tap(addChip);
        await tester.pumpAndSettle();
      }

      // Add a tank so the tank-card editor + TanksOp payload are exercised.
      await tester.ensureVisible(find.text('Add Cylinder'));
      await tester.tap(find.text('Add Cylinder'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('tank Update mode edits specs and keeps pressures', (
      tester,
    ) async {
      // The #797 shape: an imported dive whose tank has pressures but no
      // cylinder identity.
      final dive = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'tank-upd-1'),
      );
      await repository.bulkAddTank([
        dive.id,
      ], const DiveTank(id: '', startPressure: 200, endPressure: 50));

      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [dive.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Update').first);
      await tester.tap(find.text('Update').first);
      await tester.pumpAndSettle();

      // The spec editor replaces the add/replace tank list.
      expect(find.byType(BulkTankSpecsEditor), findsOneWidget);

      // Gate the Volume field on, then type the new cylinder size.
      final volumeChip = find.widgetWithText(FilterChip, 'Volume');
      await tester.ensureVisible(volumeChip);
      await tester.tap(volumeChip);
      await tester.pumpAndSettle();

      // Scope to the TankEditor: the gate chip carries the same label.
      final volumeField = find.descendant(
        of: find.byType(TankEditor),
        matching: find.ancestor(
          of: find.text('Volume'),
          matching: find.byType(TextFormField),
        ),
      );
      await tester.ensureVisible(volumeField);
      await tester.enterText(volumeField, '11.1');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final tanks = (await repository.getDiveById(dive.id))!.tanks;
      expect(tanks.length, 1); // no second tank appended
      expect(tanks.single.volume, 11.1);
      expect(tanks.single.startPressure, 200); // pressures survive
      expect(tanks.single.endPressure, 50);
    });

    testWidgets('tank Update Name gate writes the typed name', (tester) async {
      // TankEditor has no name input, so the spec editor must supply one;
      // without it the Name gate could only ever write null.
      final dive = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'tank-name-1'),
      );
      await repository.bulkAddTank([
        dive.id,
      ], const DiveTank(id: '', name: 'Old', startPressure: 200));

      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [dive.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Update').first);
      await tester.tap(find.text('Update').first);
      await tester.pumpAndSettle();

      final nameChip = find.widgetWithText(FilterChip, 'Name');
      await tester.ensureVisible(nameChip);
      await tester.tap(nameChip);
      await tester.pumpAndSettle();

      final nameField = find.byKey(const ValueKey('bulk-tank-spec-name'));
      await tester.ensureVisible(nameField);
      await tester.enterText(nameField, 'Primary');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final tanks = (await repository.getDiveById(dive.id))!.tanks;
      expect(tanks.single.name, 'Primary');
      expect(tanks.single.startPressure, 200);
    });

    // Issue #4412: a sidemount pair gets left and right on every dive whose
    // tanks line up, and the confirm dialog names the dives that do not.
    group('tank roles by position', () {
      const staged = DiveTank(id: '', role: TankRole.stage, startPressure: 200);

      Future<void> pumpForm(WidgetTester tester, List<String> ids) async {
        final overrides = await getBaseOverrides();
        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(overrides).cast(),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: BulkDiveEditPage(diveIds: ids, embedded: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tapText(WidgetTester tester, Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<List<TankRole>> rolesOf(String id) async => [
        for (final t in (await repository.getDiveById(id))!.tanks) t.role,
      ];

      Future<void> tickRoleByPosition(WidgetTester tester) async {
        await tapText(tester, find.text('Update').first);
        await tapText(tester, find.widgetWithText(FilterChip, 'Role'));
        await tapText(tester, find.text('Role by cylinder position'));
      }

      testWidgets('sets roles on matching dives and reports the others', (
        tester,
      ) async {
        final pair = await repository.createDive(
          createTestDiveWithBottomTime().copyWith(id: 'sm-pair'),
        );
        final three = await repository.createDive(
          createTestDiveWithBottomTime().copyWith(id: 'sm-three'),
        );
        await repository.bulkAddTanks([pair.id], const [staged, staged]);
        await repository.bulkAddTanks(
          [three.id],
          const [staged, staged, staged],
        );

        await pumpForm(tester, [pair.id, three.id]);
        await tickRoleByPosition(tester);
        await tapText(tester, find.text('Save'));

        expect(
          find.text(
            "1 dive doesn't match the cylinder positions, so its cylinder roles "
            'stay as they are.',
          ),
          findsOneWidget,
        );
        await tapText(tester, find.text('Apply'));

        expect(await rolesOf(pair.id), [
          TankRole.sidemountLeft,
          TankRole.sidemountRight,
        ]);
        expect(await rolesOf(three.id), [
          TankRole.stage,
          TankRole.stage,
          TankRole.stage,
        ]);
        final pairTanks = (await repository.getDiveById(pair.id))!.tanks;
        expect(pairTanks.map((t) => t.startPressure), [200, 200]);
      });

      testWidgets('switching back to Same role writes the template role', (
        tester,
      ) async {
        final dive = await repository.createDive(
          createTestDiveWithBottomTime().copyWith(id: 'sm-same'),
        );
        await repository.bulkAddTanks([dive.id], const [staged, staged]);

        await pumpForm(tester, [dive.id]);
        await tickRoleByPosition(tester);
        await tapText(tester, find.text('Same role on every cylinder'));
        // The template role picker is back, still on its default.
        await tapText(tester, find.byKey(const ValueKey('tank-role-backGas')));
        await tapText(tester, find.text('Deco').last);
        await tapText(tester, find.text('Save'));
        await tapText(tester, find.text('Apply'));

        expect(await rolesOf(dive.id), [TankRole.deco, TankRole.deco]);
      });

      testWidgets('unticking Role sends no roles at all', (tester) async {
        final dive = await repository.createDive(
          createTestDiveWithBottomTime().copyWith(id: 'sm-untick'),
        );
        await repository.bulkAddTanks([dive.id], const [staged, staged]);

        await pumpForm(tester, [dive.id]);
        await tickRoleByPosition(tester);
        await tapText(tester, find.widgetWithText(FilterChip, 'Role'));
        await tapText(tester, find.widgetWithText(FilterChip, 'Name'));
        await tester.enterText(
          find.byKey(const ValueKey('bulk-tank-spec-name')),
          'Left',
        );
        await tester.pumpAndSettle();
        await tapText(tester, find.text('Save'));
        expect(find.textContaining('tank positions'), findsNothing);
        await tapText(tester, find.text('Apply'));

        final tanks = (await repository.getDiveById(dive.id))!.tanks;
        expect(tanks.map((t) => t.name), ['Left', 'Left']);
        expect(tanks.map((t) => t.role), [TankRole.stage, TankRole.stage]);
      });
    });

    testWidgets('tank Update with an empty mask still saves other changes', (
      tester,
    ) async {
      // An incomplete tank intent must not hold the rest of the edit hostage;
      // every other collection silently no-ops an empty payload.
      final dive = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'tank-empty-1'),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [dive.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tanks set to Update, but no attribute ticked.
      await tester.ensureVisible(find.text('Update').first);
      await tester.tap(find.text('Update').first);
      await tester.pumpAndSettle();

      // An unrelated scalar change that must still apply.
      final favoriteGate = find.ancestor(
        of: find.text('Favorite'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(favoriteGate);
      await tester.tap(
        find.descendant(of: favoriteGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: favoriteGate, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect((await repository.getDiveById(dive.id))!.isFavorite, isTrue);
    });

    testWidgets('tank Update with no attribute chosen explains why', (
      tester,
    ) async {
      await pumpBulk(tester);

      await tester.ensureVisible(find.text('Update').first);
      await tester.tap(find.text('Update').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // The tank-specific hint, not the generic "turn on a field" one.
      expect(
        find.text('Choose at least one cylinder attribute to update.'),
        findsOneWidget,
      );
      expect(find.text('Apply'), findsNothing); // no confirm dialog
    });

    testWidgets('notes Append mode applies an appended note', (tester) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'note-1'),
      );
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(overrides).cast(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: [d1.id], embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Notes is the last gate; enable it, switch to Append, and type.
      final notesGate = find.byType(BulkFieldGate).last;
      await tester.ensureVisible(notesGate);
      await tester.tap(
        find.descendant(of: notesGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: notesGate, matching: find.text('Append')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: notesGate, matching: find.byType(TextField)),
        'extra log',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
    });
    Finder gateOf(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(BulkFieldGate),
    );

    Future<void> fillGate(
      WidgetTester tester,
      String label,
      String text,
    ) async {
      await tester.ensureVisible(gateOf(label));
      await tester.tap(
        find.descendant(of: gateOf(label), matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: gateOf(label), matching: find.byType(TextField)),
        text,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('bulk boat rows capitalize like the single editor', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'caps-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'caps-2'),
      );
      await pumpBulkDives(tester, [d1.id, d2.id]);

      TextCapitalization capitalizationOf(String label) => tester
          .widget<TextField>(
            find.descendant(
              of: gateOf(label),
              matching: find.byType(TextField),
            ),
          )
          .textCapitalization;
      expect(capitalizationOf('Operator'), TextCapitalization.words);
      expect(capitalizationOf('Boat'), TextCapitalization.words);
      expect(capitalizationOf('Captain'), TextCapitalization.words);
      expect(
        capitalizationOf('Surface Conditions'),
        TextCapitalization.sentences,
      );
    });

    testWidgets('the Captain gate sets every selected dive (#3229)', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'cap-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'cap-2',
          boatCaptain: 'Old',
        ),
      );
      await pumpBulkDives(tester, [d1.id, d2.id]);

      await fillGate(tester, 'Captain', '  Rik ');
      await saveBulk(tester);

      expect((await repository.getDiveById(d1.id))!.boatCaptain, 'Rik');
      expect((await repository.getDiveById(d2.id))!.boatCaptain, 'Rik');
    });

    testWidgets('an enabled Captain gate holding only spaces clears it', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'cap-3',
          boatCaptain: 'Rik',
        ),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: 'cap-4',
          boatCaptain: 'Ana',
        ),
      );
      await pumpBulkDives(tester, [d1.id, d2.id]);

      await fillGate(tester, 'Captain', '   ');
      await saveBulk(tester);

      expect((await repository.getDiveById(d1.id))!.boatCaptain, isNull);
      expect((await repository.getDiveById(d2.id))!.boatCaptain, isNull);
    });

    testWidgets('the Surface Conditions gate sets every dive (#3229)', (
      tester,
    ) async {
      final d1 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'sea-1'),
      );
      final d2 = await repository.createDive(
        createTestDiveWithBottomTime().copyWith(id: 'sea-2'),
      );
      await pumpBulkDives(tester, [d1.id, d2.id]);

      await fillGate(tester, 'Surface Conditions', 'Calm');
      await saveBulk(tester);

      expect((await repository.getDiveById(d1.id))!.surfaceConditions, 'Calm');
      expect((await repository.getDiveById(d2.id))!.surfaceConditions, 'Calm');
    });
  });
}

class _FixedCourseListNotifier extends StateNotifier<AsyncValue<List<Course>>>
    implements CourseListNotifier {
  _FixedCourseListNotifier(List<Course> courses)
    : super(AsyncValue.data(courses));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
