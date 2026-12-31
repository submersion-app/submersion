import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';

import '../../../../helpers/test_database.dart';
import 'media_viewer_unlock_harness.dart';

void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  // Work the test body starts (a Save tap) runs in the fake zone and moves
  // only when a pump flushes it; a read awaited in plain runAsync behind it
  // waits forever, as attachment_details_page_test did after its Save.
  testWidgets(
    'a database call finishes behind database work the fake zone holds',
    (tester) async {
      final db = DatabaseService.instance.database;
      await tester.pumpWidget(const SizedBox());
      var held = true;
      final transaction = db.transaction(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        held = false;
      });
      // Let the transaction take the database before the read queues.
      await tester.pump();

      final row = await databaseCall(
        tester,
        () => db.customSelect('SELECT 1 AS n').getSingle(),
      );

      expect(row.read<int>('n'), 1);
      expect(held, isFalse);
      await transaction;
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // A read of the page's still waits when the test body ends, behind database
  // work on the real clock. Its turn comes after the last pump, so closing the
  // database in tearDown waited for it forever (issue #6279).
  Future<void> leaveWorkWaiting(WidgetTester tester) async {
    final db = DatabaseService.instance.database;
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      unawaited(
        db.transaction(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        ),
      );
    });
    unawaited(db.transaction(() => db.customSelect('SELECT 1').get()));
    await tester.pump();
  }

  testViewer(
    'a viewer test ends while the page still waits for the database',
    leaveWorkWaiting,
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'a viewer test that fails then reports its own error, and does not hang',
    (tester) async {
      // Not expectLater, which allows no pump until its future is done.
      Object? reported;
      try {
        await runThenCloseViewer(tester, (tester) async {
          await leaveWorkWaiting(tester);
          throw StateError('the test failed');
        });
      } catch (e) {
        reported = e;
      }

      expect(
        reported,
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'the test failed',
        ),
      );
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('a database call that fails throws its error', (tester) async {
    await tester.pumpWidget(const SizedBox());

    await expectLater(
      databaseCall<void>(tester, () => Future.error(StateError('no row'))),
      throwsA(isA<StateError>()),
    );
  });

  // A debounce longer than a default settle, on whichever clock the page
  // subscribed in.
  for (final real in [true, false]) {
    testWidgets('a wait for a change sees a timer on the '
        '${real ? 'real' : 'fake'} clock', (tester) async {
      await tester.pumpWidget(const SizedBox());
      var changed = false;
      Future<void> start() async =>
          Timer(const Duration(milliseconds: 500), () => changed = true);
      await (real ? tester.runAsync(start) : start());

      await settleViewerUntil(tester, () => changed, reason: 'the change');

      expect(changed, isTrue);
    });
  }

  testWidgets('a wait for a change that never comes fails, naming it', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());

    await expectLater(
      settleViewerUntil(
        tester,
        () => false,
        reason: 'the change',
        maxRounds: 2,
      ),
      throwsA(
        isA<TestFailure>().having(
          (failure) => failure.message,
          'message',
          contains('the change'),
        ),
      ),
    );
  });
}
