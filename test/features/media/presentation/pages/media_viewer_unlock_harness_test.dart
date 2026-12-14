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

  testWidgets('a database call that fails throws its error', (tester) async {
    await tester.pumpWidget(const SizedBox());

    await expectLater(
      databaseCall<void>(tester, () => Future.error(StateError('no row'))),
      throwsA(isA<StateError>()),
    );
  });
}
