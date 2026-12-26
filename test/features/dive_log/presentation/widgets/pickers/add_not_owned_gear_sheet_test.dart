import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/add_not_owned_gear_sheet.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/test_database.dart';

/// Keeps what it was asked to create, and saves only once [gate] opens.
class _FakeRepository extends EquipmentRepository {
  final created = <EquipmentItem>[];
  Completer<void>? gate;
  bool fail = false;

  @override
  Future<EquipmentItem> createEquipmentWithTags(
    EquipmentItem equipment,
    List<String> tagIds,
  ) async {
    created.add(equipment);
    await gate?.future;
    if (fail) throw StateError('disk full');
    return equipment.copyWith(id: 'new-${created.length}');
  }
}

/// Saves the row, then fails on the attributes, the first time only.
class _HalfSavingRepository extends EquipmentRepository {
  bool broken = true;

  @override
  Future<List<EquipmentAttribute>> saveAttributes(
    String equipmentId,
    List<EquipmentAttribute> desired, {
    bool preserveSystem = true,
  }) async {
    if (broken) throw StateError('disk full');
    return super.saveAttributes(
      equipmentId,
      desired,
      preserveSystem: preserveSystem,
    );
  }
}

/// The sheet that records gear a diver used without owning it (issue #3326).
void main() {
  final t = DateTime(2025);
  final type = find.byKey(const ValueKey('not-owned-type'));
  final name = find.byKey(const ValueKey('not-owned-name'));
  final from = find.byKey(const ValueKey('gear-borrowed-from'));
  final notes = find.byKey(const ValueKey('not-owned-notes'));
  final add = find.byKey(const ValueKey('not-owned-add'));

  /// Opens the sheet; the list holds what it returned once it closes.
  Future<List<EquipmentItem?>> open(
    WidgetTester tester,
    EquipmentRepository repository, {
    String? diverId = 'reed',
    EquipmentType? initialType,
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    final results = <EquipmentItem?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          defaultCurrencyProvider.overrideWithValue('EUR'),
          allBuddiesProvider.overrideWith(
            (ref) async => [
              Buddy(id: 'b1', name: 'Reed', createdAt: t, updatedAt: t),
            ],
          ),
          allDiveCentersProvider.overrideWith(
            (ref) async => [
              DiveCenter(
                id: 'c1',
                name: 'Reef Divers',
                createdAt: t,
                updatedAt: t,
              ),
            ],
          ),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => results.add(
                  await showAddNotOwnedGearSheet(
                    context,
                    diverId: diverId,
                    initialType: initialType,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('a type and a name are required', (tester) async {
    final repository = _FakeRepository();
    await open(tester, repository);
    expect(find.text("Add gear you don't own"), findsOneWidget);
    expect(find.text('Please choose a type'), findsNothing);
    expect(find.text('Please enter a name'), findsNothing);

    await tester.enterText(name, '   ');
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(find.text('Please choose a type'), findsOneWidget);
    expect(find.text('Please enter a name'), findsOneWidget);
    expect(repository.created, isEmpty);

    // Each goes once it is put right.
    await tester.enterText(name, 'Avanti');
    await tester.pumpAndSettle();
    expect(find.text('Please enter a name'), findsNothing);
    await tester.tap(type);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Fins');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fins').last);
    await tester.pumpAndSettle();
    expect(find.text('Please choose a type'), findsNothing);
  });

  testWidgets('a fill card is not offered: no dive wears one (#6093)', (
    tester,
  ) async {
    final card = find.byKey(const ValueKey('equipment-type-picker-fillCard'));
    final battery = find.byKey(const ValueKey('equipment-type-picker-battery'));
    await open(
      tester,
      _FakeRepository(),
      // What the gear picker's filter was left on.
      initialType: EquipmentType.fillCard,
    );
    expect(
      find.descendant(of: type, matching: find.text('Fill card')),
      findsNothing,
    );

    await tester.tap(type);
    await tester.pumpAndSettle();
    expect(battery, findsOneWidget);
    expect(card, findsNothing);

    await tester.enterText(find.byType(TextField).last, 'card');
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });

  testWidgets('it stores gear that is not owned, for the diver given', (
    tester,
  ) async {
    final repository = _FakeRepository();
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    expect(
      find.descendant(of: type, matching: find.text('Fins')),
      findsOneWidget,
    );

    await tester.enterText(name, ' Avanti ');
    await tester.enterText(from, ' Reef Divers ');
    await tester.enterText(notes, 'Size L');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();

    final item = repository.created.single;
    expect(item.name, 'Avanti');
    expect(item.type, EquipmentType.fins);
    expect(item.status, EquipmentStatus.rental);
    expect(item.isActive, isFalse);
    expect(item.diverId, 'reed');
    expect(item.borrowedFrom, 'Reef Divers');
    expect(item.notes, 'Size L');
    // What a price typed after buying it is read in.
    expect(item.purchaseCurrency, 'EUR');
    expect(add, findsNothing);
    expect(results.single!.id, 'new-1');
  });

  testWidgets(
    'a blank From stores nothing, and no diver means the active one',
    (tester) async {
      final repository = _FakeRepository();
      await open(
        tester,
        repository,
        diverId: null,
        initialType: EquipmentType.fins,
      );

      await tester.enterText(name, 'Avanti');
      await tester.enterText(from, '   ');
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();

      final item = repository.created.single;
      expect(item.diverId, 'me');
      expect(
        item.attributes.where((a) => a.key == EquipmentAttrKeys.borrowedFrom),
        isEmpty,
      );
    },
  );

  testWidgets('two taps while it saves create one item', (tester) async {
    final repository = _FakeRepository()..gate = Completer<void>();
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    await tester.enterText(name, 'Avanti');
    await tester.pumpAndSettle();

    await tester.tap(add);
    await tester.tap(add, warnIfMissed: false);
    await tester.pump();
    await tester.tap(add, warnIfMissed: false);
    await tester.pump();
    repository.gate!.complete();
    await tester.pumpAndSettle();

    expect(repository.created, hasLength(1));
    expect(results, hasLength(1));
  });

  testWidgets('closed while it saves, the item is still handed back', (
    tester,
  ) async {
    final repository = _FakeRepository()..gate = Completer<void>();
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    await tester.enterText(name, 'Avanti');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pump();

    // A tap beside the sheet.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(add, findsNothing);
    repository.gate!.complete();
    await tester.pumpAndSettle();

    expect(repository.created, hasLength(1));
    expect(results.single?.id, 'new-1');
  });

  testWidgets('a save that ends while the sheet closes pops nothing else', (
    tester,
  ) async {
    final repository = _FakeRepository()..gate = Completer<void>();
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    await tester.enterText(name, 'Avanti');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Still sliding away.
    expect(add, findsOneWidget);
    repository.gate!.complete();
    await tester.pumpAndSettle();

    expect(add, findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(results.single?.id, 'new-1');
  });

  testWidgets('a save that ends under the type list closes both', (
    tester,
  ) async {
    final repository = _FakeRepository()..gate = Completer<void>();
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    await tester.enterText(name, 'Avanti');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pump();

    await tester.tap(type);
    await tester.pumpAndSettle();
    repository.gate!.complete();
    await tester.pumpAndSettle();

    expect(add, findsNothing);
    expect(find.text('open').hitTestable(), findsOneWidget);
    expect(results.single?.id, 'new-1');
  });

  testWidgets('closed while it saves, a save that fails still says so', (
    tester,
  ) async {
    final repository = _FakeRepository()
      ..gate = Completer<void>()
      ..fail = true;
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    await tester.enterText(name, 'Avanti');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pump();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    repository.gate!.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('Could not add the gear. Try again.'), findsOneWidget);
    expect(results, [null]);
    await tester.pumpAndSettle();
  });

  testWidgets('a failed save keeps the sheet and all its text', (tester) async {
    final repository = _FakeRepository()..fail = true;
    final results = await open(
      tester,
      repository,
      initialType: EquipmentType.fins,
    );
    await tester.enterText(name, 'Avanti');
    await tester.enterText(from, 'A stranger');
    await tester.enterText(notes, 'Size L');
    await tester.pumpAndSettle();

    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(find.text('Could not add the gear. Try again.'), findsOneWidget);
    for (final text in ['Fins', 'Avanti', 'A stranger', 'Size L']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(results, isEmpty);

    repository.fail = false;
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(results.single!.name, 'Avanti');
  });

  testWidgets('closing it adds nothing', (tester) async {
    final repository = _FakeRepository();
    final results = await open(tester, repository);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(results, [null]);
    expect(repository.created, isEmpty);
  });

  testWidgets('suggestions show above the keyboard', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, _FakeRepository(), initialType: EquipmentType.fins);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();

    await tester.enterText(from, 'Ree');
    await tester.pumpAndSettle();

    final field = tester.getRect(from);
    for (final suggestion in ['Reed', 'Reef Divers']) {
      final rect = tester.getRect(find.text(suggestion));
      expect(rect.bottom, lessThanOrEqualTo(844 - 336), reason: suggestion);
      expect(rect.overlaps(field), isFalse, reason: suggestion);
    }
    // Against the field, not at the far end of the free space.
    final lowest = tester.getRect(find.text('Reef Divers')).bottom;
    expect(field.top - lowest, lessThan(40));
  });

  testWidgets('it fits a small phone with large French text and a keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeRepository();
    await open(tester, repository, locale: const Locale('fr'), textScale: 2);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(find.text('Veuillez choisir un type'), findsOneWidget);
    expect(find.text('Veuillez entrer un nom'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('in the database', () {
    setUp(() async {
      final db = await setUpTestDatabase();
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('me', 'Me', 1, 1)",
      );
    });
    tearDown(tearDownTestDatabase);

    testWidgets('a save that fails halfway leaves nothing to double', (
      tester,
    ) async {
      final repository = _HalfSavingRepository();
      final results = await open(
        tester,
        repository,
        diverId: null,
        initialType: EquipmentType.fins,
      );
      await tester.enterText(name, 'Avanti');
      await tester.enterText(from, 'Reef Divers');
      await tester.pumpAndSettle();

      Future<List<EquipmentItem>> stored() async =>
          (await tester.runAsync(repository.getAllEquipment))!;
      Future<void> tapAdd() async {
        await tester.runAsync(() async {
          await tester.tap(add);
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pumpAndSettle();
      }

      await tapAdd();
      expect(find.text('Could not add the gear. Try again.'), findsOneWidget);
      expect(await stored(), isEmpty);

      repository.broken = false;
      await tapAdd();
      final item = (await stored()).single;
      expect((item.name, item.borrowedFrom), ('Avanti', 'Reef Divers'));
      expect(results.single!.id, item.id);
    });
  });
}
