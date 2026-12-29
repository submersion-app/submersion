import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/reassign_tank_picker.dart';

import '../../../../../helpers/test_app.dart';

final _dive = Dive(
  id: 'd1',
  dateTime: DateTime.utc(2026, 7, 1, 10),
  tanks: const [
    DiveTank(
      id: 'a',
      name: 'O2',
      gasMix: GasMix(o2: 100, he: 0),
      order: 0,
      computerId: 'comp-1',
    ),
    DiveTank(
      id: 'b',
      name: 'Dil',
      gasMix: GasMix(o2: 21, he: 0),
      order: 1,
      computerId: 'comp-1',
    ),
    DiveTank(
      id: 'c',
      gasMix: GasMix(o2: 50, he: 0),
      order: 2,
      computerId: 'comp-2',
    ),
    DiveTank(id: 'd', gasMix: GasMix(o2: 32, he: 0), order: 3),
  ],
);

Widget _host({
  required String excludeTankId,
  required List<String?> picked,
  List<DiveTank>? tanks,
  List<DiveTank>? listed,
  Dive? dive,
}) => testAppInShell(
  overrides: [diveProvider.overrideWith((ref, id) async => dive ?? _dive)],
  child: Consumer(
    builder: (context, ref, _) => ElevatedButton(
      onPressed: () async {
        picked.add(
          await showReassignTankPicker(
            context,
            ref,
            diveId: 'd1',
            excludeTankId: excludeTankId,
            tanks: tanks,
            listed: listed,
          ),
        );
      },
      child: const Text('OPEN'),
    ),
  ),
);

void main() {
  testWidgets('offers only tanks attributed to the same computer', (
    tester,
  ) async {
    final picked = <String?>[];
    await tester.pumpWidget(_host(excludeTankId: 'a', picked: picked));
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.text('Dil (Air)'), findsOneWidget);
    // comp-2's tank and the unattributed manual tank are not stable targets.
    expect(find.textContaining('EAN50'), findsNothing);
    expect(find.textContaining('EAN32'), findsNothing);

    await tester.tap(find.text('Dil (Air)'));
    await tester.pumpAndSettle();
    expect(picked, ['b']);
  });

  const swapped = [
    DiveTank(id: 'ean50', name: 'Deco', gasMix: GasMix(o2: 50)),
    DiveTank(id: 'air', name: 'Main', order: 1),
    DiveTank(id: 'x', name: 'Moved', order: 2),
  ];

  testWidgets('lists a stored dive in gas order (issue #5806)', (tester) async {
    await tester.pumpWidget(
      _host(
        excludeTankId: 'x',
        picked: [],
        dive: _dive.copyWith(tanks: swapped),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.textContaining('Main')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Deco')).dy),
    );
  });

  testWidgets('numbers a cylinder by its place among all the editor lists, '
      'offering only those it may go to (issue #5806)', (tester) async {
    DiveTank unnamed(String id, double o2) => DiveTank(
      id: id,
      volume: 12,
      gasMix: GasMix(o2: o2),
    );
    final listed = [
      unnamed('added', 21),
      unnamed('left', 32),
      unnamed('right', 32),
    ];
    await tester.pumpWidget(
      _host(
        excludeTankId: 'left',
        picked: [],
        tanks: listed.sublist(1),
        listed: listed,
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.byType(SimpleDialogOption), findsOneWidget);
    expect(find.text('Cylinder 3 (EAN32)'), findsOneWidget);
  });

  testWidgets('keeps the order of the cylinders an editor hands it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(excludeTankId: 'x', picked: [], tanks: swapped),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.textContaining('Deco')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Main')).dy),
    );
  });

  testWidgets('returns null without a dialog when nothing qualifies', (
    tester,
  ) async {
    final picked = <String?>[];
    await tester.pumpWidget(_host(excludeTankId: 'c', picked: picked));
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.byType(SimpleDialog), findsNothing);
    expect(picked, [null]);
  });
}
