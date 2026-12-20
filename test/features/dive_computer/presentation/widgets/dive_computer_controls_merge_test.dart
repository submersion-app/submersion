import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_controls.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_computer_item_merger.dart';
import '../../../../helpers/mock_providers.dart';

DiveComputer _computer({
  required String id,
  required String name,
  String? serialNumber = '3101949313',
  int diveCount = 0,
}) {
  return DiveComputer(
    id: id,
    name: name,
    diverId: 'diver-1',
    manufacturer: 'Shearwater',
    model: 'Petrel 3',
    serialNumber: serialNumber,
    connectionType: 'bluetooth',
    diveCount: diveCount,
    equipmentId: 'gear-$id',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

void main() {
  late FakeComputerItemMerger merger;

  setUp(() {
    merger = FakeComputerItemMerger();
  });

  /// Routes the detail page for every computer in [all] so a merge that
  /// keeps another record can land on that record's page.
  Future<void> pumpDetail(
    WidgetTester tester, {
    required DiveComputer computer,
    required List<DiveComputer> all,
    List<EquipmentItem> handAdded = const [],
    String? itemOwner,
    String? activeDiverId,
  }) async {
    final router = GoRouter(
      initialLocation: '/dive-computers/${computer.id}',
      routes: [
        GoRoute(
          path: '/equipment/:id',
          builder: (context, state) =>
              Scaffold(body: Text('ITEM ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/dive-computers/:id',
          builder: (context, state) => Scaffold(
            body: SingleChildScrollView(
              child: DiveComputerControls(
                computerId: state.pathParameters['id']!,
              ),
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          computerItemMergerProvider.overrideWithValue(merger),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => activeDiverId,
          ),
          allDiveComputersProvider.overrideWith((ref) async => all),
          computerItemsProvider.overrideWith(
            (ref) async => [
              for (final c in all)
                (
                  item: EquipmentItem(
                    id: 'gear-${c.id}',
                    diverId: itemOwner,
                    name: c.name,
                    type: EquipmentType.computer,
                  ),
                  computers: [c],
                ),
              for (final item in handAdded)
                (item: item, computers: const <DiveComputer>[]),
            ],
          ),
          for (final c in all)
            diveComputerByIdProvider(c.id).overrideWith((ref) async => c),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('DiveComputerControls duplicate banner', () {
    testWidgets('names the record that shares this serial number', (
      tester,
    ) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3', diveCount: 21);
      final ssss = _computer(id: 'b', name: 'ssss', diveCount: 2);

      await pumpDetail(tester, computer: petrel, all: [petrel, ssss]);

      expect(find.byKey(const ValueKey('duplicate_banner')), findsOneWidget);
      expect(
        find.textContaining('ssss reports the same serial'),
        findsOneWidget,
      );
    });

    testWidgets('counts the records instead of listing names', (tester) async {
      // The singular message reads "{name} reports...", so joining two names
      // into it would render "ssss, ipad reports the same serial number".
      final petrel = _computer(id: 'a', name: 'Petrel 3', diveCount: 21);
      final ssss = _computer(id: 'b', name: 'ssss', diveCount: 2);
      final ipad = _computer(id: 'c', name: 'ipad', diveCount: 1);

      await pumpDetail(tester, computer: petrel, all: [petrel, ssss, ipad]);

      expect(find.byKey(const ValueKey('duplicate_banner')), findsOneWidget);
      expect(
        find.textContaining('2 other saved records report the same serial'),
        findsOneWidget,
      );
      expect(find.textContaining('ssss, ipad'), findsNothing);
    });

    testWidgets('stays hidden when no other record matches', (tester) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3');
      final other = _computer(id: 'b', name: 'Perdix', serialNumber: '7');

      await pumpDetail(tester, computer: petrel, all: [petrel, other]);

      expect(find.byKey(const ValueKey('duplicate_banner')), findsNothing);
    });

    testWidgets('its Merge button opens the sheet with both records', (
      tester,
    ) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3', diveCount: 21);
      final ssss = _computer(id: 'b', name: 'ssss', diveCount: 2);

      await pumpDetail(tester, computer: petrel, all: [petrel, ssss]);
      await tester.tap(find.byKey(const ValueKey('duplicate_banner_merge')));
      await tester.pumpAndSettle();

      expect(find.text('Merge Dive Computers'), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_keep_gear-a')), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_keep_gear-b')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.keptItemId, 'gear-a');
      expect(merger.itemIds, ['gear-a', 'gear-b']);
      expect(find.text('1 item merged into Petrel 3'), findsOneWidget);
    });
  });

  group('DiveComputerControls merge action', () {
    testWidgets('lists the other computers with same-serial ones flagged', (
      tester,
    ) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3');
      final ssss = _computer(id: 'b', name: 'ssss');
      final perdix = _computer(id: 'c', name: 'Perdix', serialNumber: '7');

      await pumpDetail(tester, computer: petrel, all: [perdix, petrel, ssss]);
      await tester.tap(find.byKey(const ValueKey('dive_computer_merge')));
      await tester.pumpAndSettle();

      expect(find.text('Merge with'), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_pick_gear-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_pick_gear-c')), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_pick_gear-a')), findsNothing);
      expect(find.text('Same serial number'), findsOneWidget);
    });

    testWidgets('explains when there is nothing to merge with', (tester) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3');

      await pumpDetail(tester, computer: petrel, all: [petrel]);
      await tester.tap(find.byKey(const ValueKey('dive_computer_merge')));
      await tester.pumpAndSettle();

      expect(
        find.text('There are no other computers to merge with.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'moves to the surviving record\'s item when this one is folded in',
      (tester) async {
        final petrel = _computer(id: 'a', name: 'Petrel 3', diveCount: 2);
        final ssss = _computer(id: 'b', name: 'ssss', diveCount: 21);

        await pumpDetail(tester, computer: petrel, all: [petrel, ssss]);
        await tester.tap(find.byKey(const ValueKey('dive_computer_merge')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('merge_pick_gear-b')));
        await tester.pumpAndSettle();

        // ssss has more dives, so its item is kept by default.
        await tester.tap(find.byKey(const ValueKey('merge_confirm')));
        await tester.pumpAndSettle();

        expect(merger.keptItemId, 'gear-b');
        expect(merger.itemIds, ['gear-a', 'gear-b']);
        // The survivor's Equipment item is the page now (#3676).
        expect(find.text('ITEM gear-b'), findsOneWidget);
      },
    );
    testWidgets('lists items added by hand too (issue #5840)', (tester) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3');
      const hand = EquipmentItem(
        id: 'hand',
        name: 'My Petrel',
        type: EquipmentType.computer,
      );

      await pumpDetail(
        tester,
        computer: petrel,
        all: [petrel],
        handAdded: [hand],
      );
      await tester.tap(find.byKey(const ValueKey('dive_computer_merge')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('merge_pick_hand')), findsOneWidget);
      expect(find.text('Added by hand'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('merge_pick_hand')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('merge_keep_hand')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.keptItemId, 'hand');
      // This page's item was folded into the one added by hand.
      expect(find.text('ITEM hand'), findsOneWidget);
    });
    testWidgets("offers no Merge on another diver's shared computer", (
      tester,
    ) async {
      final petrel = _computer(id: 'a', name: 'Petrel 3');

      await pumpDetail(
        tester,
        computer: petrel,
        all: [petrel],
        itemOwner: 'wife',
        activeDiverId: 'me',
      );

      expect(find.byKey(const ValueKey('dive_computer_merge')), findsNothing);
    });
  });

  group('DiveComputerControls duplicate behind the same item', () {
    testWidgets('the banner opens the records sheet for that one item', (
      tester,
    ) async {
      final mac = _computer(id: 'a', name: 'Petrel 3', diveCount: 21);
      final ipad = DiveComputer(
        id: 'b',
        name: 'Petrel 3',
        diverId: 'diver-1',
        manufacturer: 'Shearwater',
        model: 'Petrel 3',
        serialNumber: '3101949313',
        equipmentId: 'gear-a',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final router = GoRouter(
        initialLocation: '/dive-computers/a',
        routes: [
          GoRoute(
            path: '/dive-computers/:id',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(
                child: DiveComputerControls(computerId: 'a'),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            computerItemMergerProvider.overrideWithValue(merger),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
            allDiveComputersProvider.overrideWith((ref) async => [mac, ipad]),
            diveComputerByIdProvider('a').overrideWith((ref) async => mac),
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'gear-a',
                    name: 'Petrel 3',
                    type: EquipmentType.computer,
                  ),
                  computers: [mac, ipad],
                ),
              ],
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('duplicate_banner_merge')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('This computer has 2 records'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.itemIds, ['gear-a']);
      expect(merger.keptItemId, 'gear-a');
    });
    testWidgets('the picker offers to combine this item\'s records when they '
        'share no serial', (tester) async {
      // No serial on either record, so no banner: the picker is the only way.
      final mac = _computer(id: 'a', name: 'Petrel 3', serialNumber: null);
      final ipad = DiveComputer(
        id: 'b',
        name: 'Petrel 3',
        diverId: 'diver-1',
        equipmentId: 'gear-a',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final router = GoRouter(
        initialLocation: '/dive-computers/a',
        routes: [
          GoRoute(
            path: '/dive-computers/:id',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(
                child: DiveComputerControls(computerId: 'a'),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            computerItemMergerProvider.overrideWithValue(merger),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
            allDiveComputersProvider.overrideWith((ref) async => [mac, ipad]),
            diveComputerByIdProvider('a').overrideWith((ref) async => mac),
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'gear-a',
                    name: 'Petrel 3',
                    type: EquipmentType.computer,
                  ),
                  computers: [mac, ipad],
                ),
              ],
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('duplicate_banner')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dive_computer_merge')));
      await tester.pumpAndSettle();

      expect(
        find.text('There are no other computers to merge with.'),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('merge_pick_records')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This computer has 2 records'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.itemIds, ['gear-a']);
    });
    testWidgets('a record with no item offers Merge into an item', (
      tester,
    ) async {
      final loose = DiveComputer(
        id: 'a',
        name: 'Petrel 3',
        diverId: 'diver-1',
        serialNumber: '3101949313',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final other = _computer(id: 'b', name: 'Perdix', serialNumber: '7');
      final router = GoRouter(
        initialLocation: '/dive-computers/a',
        routes: [
          GoRoute(
            path: '/equipment/:id',
            builder: (context, state) =>
                Scaffold(body: Text('ITEM ${state.pathParameters['id']}')),
          ),
          GoRoute(
            path: '/dive-computers/:id',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(
                child: DiveComputerControls(computerId: 'a'),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            computerItemMergerProvider.overrideWithValue(merger),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
            allDiveComputersProvider.overrideWith(
              (ref) async => [loose, other],
            ),
            diveComputerByIdProvider('a').overrideWith((ref) async => loose),
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'gear-b',
                    name: 'Perdix',
                    type: EquipmentType.computer,
                  ),
                  computers: [other],
                ),
              ],
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('dive_computer_merge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('merge_pick_gear-b')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('merge_loose_a')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.itemIds, ['gear-b']);
      expect(merger.looseComputerIds, ['a']);
      // This record now belongs to the kept item, so the page moves there.
      expect(find.text('ITEM gear-b'), findsOneWidget);
    });

    testWidgets('the banner on a record with no item merges it into the '
        'duplicate\'s item', (tester) async {
      final loose = DiveComputer(
        id: 'a',
        name: 'Petrel 3',
        diverId: 'diver-1',
        manufacturer: 'Shearwater',
        model: 'Petrel 3',
        serialNumber: '3101949313',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final twin = _computer(id: 'b', name: 'Petrel 3 (iPad)');
      final router = GoRouter(
        initialLocation: '/dive-computers/a',
        routes: [
          GoRoute(
            path: '/equipment/:id',
            builder: (context, state) =>
                Scaffold(body: Text('ITEM ${state.pathParameters['id']}')),
          ),
          GoRoute(
            path: '/dive-computers/:id',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(
                child: DiveComputerControls(computerId: 'a'),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            computerItemMergerProvider.overrideWithValue(merger),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
            allDiveComputersProvider.overrideWith((ref) async => [loose, twin]),
            diveComputerByIdProvider('a').overrideWith((ref) async => loose),
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'gear-b',
                    name: 'Petrel 3 (iPad)',
                    type: EquipmentType.computer,
                  ),
                  computers: [twin],
                ),
              ],
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('duplicate_banner_merge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.itemIds, ['gear-b']);
      expect(merger.looseComputerIds, ['a']);
      expect(find.text('ITEM gear-b'), findsOneWidget);
    });
    testWidgets("another diver's record with no item offers no Merge", (
      tester,
    ) async {
      final theirs = DiveComputer(
        id: 'a',
        name: 'Teric',
        diverId: 'wife',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            computerItemMergerProvider.overrideWithValue(merger),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
            allDiveComputersProvider.overrideWith((ref) async => [theirs]),
            diveComputerByIdProvider('a').overrideWith((ref) async => theirs),
            computerItemsProvider.overrideWith((ref) async => const []),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: DiveComputerControls(computerId: 'a'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dive_computer_merge')), findsNothing);
    });
  });
}
