import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rules_fixture.dart';

/// Shows 'done' once [work] completes.
class _Waits extends StatelessWidget {
  const _Waits(this.work);

  final Future<void> work;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: FutureBuilder<void>(
      future: work,
      builder: (context, snapshot) => Text(
        snapshot.connectionState == ConnectionState.done ? 'done' : 'waiting',
      ),
    ),
  );
}

/// [settleRuleWork] waits for the real work a widget test cannot fake. How
/// much real time that takes depends on the machine: a loaded CI runner
/// needed more than a fixed budget gave, and the test then hung in its
/// tearDown (#5698).
void main() {
  testWidgets('waits past the fixed budget until the widget shows', (
    tester,
  ) async {
    final work = Completer<void>();
    // A real timer, longer than the six rounds of 60 ms the fixed budget
    // allows: the slow machine the fixed budget was not enough for.
    await tester.runAsync(() async {
      Timer(const Duration(milliseconds: 600), work.complete);
    });
    await tester.pumpWidget(_Waits(work.future));
    expect(find.text('waiting'), findsOneWidget);

    await settleRuleWork(tester, until: find.text('done'));

    expect(find.text('done'), findsOneWidget);
  });

  testWidgets('fails after maxRounds when the widget never shows', (
    tester,
  ) async {
    await tester.pumpWidget(_Waits(Completer<void>().future));

    await expectLater(
      settleRuleWork(tester, until: find.text('done'), maxRounds: 3),
      throwsA(
        isA<TestFailure>().having(
          (e) => e.message,
          'message',
          contains('after 3 rounds'),
        ),
      ),
    );
  });
}
