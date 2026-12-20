import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_item_merge_sheet.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';

import '../../../../helpers/test_app.dart';

class _FakeMerger implements ComputerItemMerger {
  _FakeMerger({this.counts = const {}, this.failWith, this.itemDives = 0});

  final Map<String, int> counts;
  final Object? failWith;
  final int itemDives;
  List<String>? mergedItemIds;
  List<String>? looseComputerIds;
  String? keptItemId;

  @override
  Future<int> countAffectedDives({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async => counts[keepItemId] ?? 0;

  @override
  Future<int> countItemDives(List<String> computerIds) async => itemDives;

  @override
  Future<DiveComputerItemMergeResult> merge({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async {
    if (failWith != null) throw failWith!;
    mergedItemIds = itemIds;
    this.looseComputerIds = looseComputerIds;
    keptItemId = keepItemId;
    return DiveComputerItemMergeResult(
      keptItemId: keepItemId,
      foldedItemIds: [
        for (final id in itemIds)
          if (id != keepItemId) id,
      ],
      mergedComputerIds: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

DiveComputer _computer(
  String id, {
  String? serial = '1A2B3C4D',
  int diveCount = 0,
  bool isFavorite = false,
}) => DiveComputer(
  id: id,
  name: 'Shearwater Research Perdix 2 Ti',
  manufacturer: 'Shearwater Research',
  model: 'Perdix 2',
  serialNumber: serial,
  diveCount: diveCount,
  isFavorite: isFavorite,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

ComputerItem _item(
  String id, {
  String name = 'Shearwater Perdix 2',
  List<DiveComputer> computers = const [],
}) => (
  item: EquipmentItem(id: id, name: name, type: EquipmentType.computer),
  computers: computers,
);

final _hand = _item('hand');
final _ti = _item(
  'ti',
  name: 'Shearwater Research Perdix 2 Ti',
  computers: [_computer('c1', diveCount: 84)],
);

void main() {
  late _FakeMerger merger;
  DiveComputerItemMergeResult? popped;

  Future<void> open(
    WidgetTester tester,
    List<ComputerItem> items, {
    _FakeMerger? fake,
    Map<String, List<DiveComputerConnection>> connections = const {},
    List<DiveComputer> loose = const [],
  }) async {
    merger = fake ?? _FakeMerger(counts: const {'ti': 84, 'hand': 85});
    popped = null;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          computerItemMergerProvider.overrideWithValue(merger),
          allDiveComputerConnectionsProvider.overrideWith(
            (ref) async => connections,
          ),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              popped = await DiveComputerItemMergeSheet.show(
                context,
                items,
                loose: loose,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists each item with its serial, dives or Added by hand', (
    tester,
  ) async {
    await open(tester, [_hand, _ti]);

    expect(find.text('Shearwater Perdix 2'), findsOneWidget);
    expect(find.text('Added by hand'), findsOneWidget);
    expect(find.textContaining('Serial 1A2B3C4D'), findsOneWidget);
    expect(find.textContaining('84 dives'), findsWidgets);
    expect(find.textContaining('2 items will become one'), findsOneWidget);
  });

  testWidgets('defaults to the item holding the default survivor', (
    tester,
  ) async {
    await open(tester, [_hand, _ti]);

    final group = tester.widget<RadioGroup<String>>(
      find.byType(RadioGroup<String>),
    );
    expect(group.groupValue, 'ti');
  });

  testWidgets('a hand-added item can be kept', (tester) async {
    await open(tester, [_hand, _ti]);

    await tester.tap(find.byKey(const ValueKey('merge_keep_hand')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merge_confirm')));
    await tester.pumpAndSettle();

    expect(merger.keptItemId, 'hand');
    expect(merger.mergedItemIds, ['hand', 'ti']);
    expect(popped?.keptItemId, 'hand');
    expect(find.byType(DiveComputerItemMergeSheet), findsNothing);
  });

  testWidgets('recounts affected dives when the kept item changes', (
    tester,
  ) async {
    await open(tester, [_hand, _ti]);
    expect(
      find.text('84 dives will move to the item you keep.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('merge_keep_hand')));
    await tester.pumpAndSettle();

    expect(
      find.text('85 dives will move to the item you keep.'),
      findsOneWidget,
    );
  });

  testWidgets('warns when the registrations report different serials', (
    tester,
  ) async {
    await open(tester, [
      _ti,
      _item('other', computers: [_computer('c2', serial: '99999999')]),
    ]);

    expect(find.byKey(const ValueKey('merge_serial_warning')), findsOneWidget);
  });

  testWidgets('a single item with two records shows the records intro', (
    tester,
  ) async {
    await open(tester, [
      _item('x', computers: [_computer('c1'), _computer('c2')]),
    ]);

    expect(
      find.textContaining('This computer has 2 records for the same device'),
      findsOneWidget,
    );
    expect(find.byType(RadioListTile<String>), findsOneWidget);
    expect(find.textContaining('2 records'), findsWidgets);
  });

  testWidgets('a failed merge keeps the sheet open and shows the error', (
    tester,
  ) async {
    await open(tester, [
      _hand,
      _ti,
    ], fake: _FakeMerger(failWith: StateError('boom')));

    await tester.tap(find.byKey(const ValueKey('merge_confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(DiveComputerItemMergeSheet), findsOneWidget);
    expect(find.textContaining('Could not merge computers'), findsOneWidget);
    expect(popped, isNull);
  });

  testWidgets('thirty items scroll without overflow at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await open(tester, [
      for (var i = 0; i < 30; i++)
        _item('i$i', computers: [_computer('c$i', diveCount: i)]),
    ]);

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('merge_keep_i29')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('merge_keep_i29')), findsOneWidget);
  });

  testWidgets('a long name and no serial wrap without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await open(tester, [
      _item(
        'long',
        name:
            'Shearwater Research Perdix 2 Ti with the long strap and '
            'the spare battery cap',
        computers: [_computer('c1', serial: null)],
      ),
      _hand,
    ]);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('No serial number'), findsOneWidget);
  });
  testWidgets('marks the item whose record is the favourite', (tester) async {
    await open(tester, [
      _hand,
      _item('fav', computers: [_computer('c9', isFavorite: true)]),
    ]);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('merge_keep_fav')),
        matching: find.byIcon(Icons.star),
      ),
      findsOneWidget,
    );
  });
  testWidgets('names how each record came in', (tester) async {
    await open(
      tester,
      [_hand, _ti],
      connections: {
        'c1': [
          DiveComputerConnection(
            id: 'c1-ble',
            computerId: 'c1',
            kind: DiveComputerConnectionKind.ble,
            firstUsedAt: DateTime(2026),
            lastUsedAt: DateTime(2026, 2),
          ),
        ],
      },
    );

    expect(find.textContaining('Bluetooth LE'), findsOneWidget);
  });

  testWidgets('Cancel closes the sheet without merging', (tester) async {
    await open(tester, [_hand, _ti]);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(DiveComputerItemMergeSheet), findsNothing);
    expect(merger.mergedItemIds, isNull);
    expect(popped, isNull);
  });
  testWidgets('a record with no item is listed and merged into the kept one', (
    tester,
  ) async {
    await open(tester, [_ti], loose: [_computer('c2', diveCount: 3)]);

    expect(find.byKey(const ValueKey('merge_loose_c2')), findsOneWidget);
    expect(find.textContaining('No Equipment item'), findsOneWidget);
    expect(find.textContaining('2 items will become one'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('merge_confirm')));
    await tester.pumpAndSettle();

    expect(merger.mergedItemIds, ['ti']);
    expect(merger.looseComputerIds, ['c2']);
  });

  testWidgets('an item with two records shows its distinct dive count', (
    tester,
  ) async {
    await open(tester, [
      _hand,
      _item(
        'x',
        computers: [
          _computer('c1', diveCount: 40),
          _computer('c2', diveCount: 40),
        ],
      ),
    ], fake: _FakeMerger(itemDives: 41));

    expect(find.textContaining('41 dives'), findsOneWidget);
    expect(find.textContaining('80 dives'), findsNothing);
  });
}
