import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../../../helpers/global_test_defaults.dart';
import 'pre_dive_runner_harness.dart';

/// An unfinished run opened in a view-only browser (issue #4165): the phone
/// that started it carries it on, and this page only shows how far it got.
void main() {
  setUp(() => ViewOnlyMode.instance.debugActive = true);
  tearDown(applyGlobalTestDefaults);

  testWidgets('offers no answer, menu, Abort or Complete', (tester) async {
    final store = await pumpRun(
      tester,
      session: run(strict: false),
      items: [step(0, minutesAgo: 1), step(1)],
    );

    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.text('Complete'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(store.writes, isEmpty);
  });

  testWidgets('does not say that it is locked', (tester) async {
    await pumpRun(tester, items: [step(0)]);
    expect(find.text('Step 0'), findsOneWidget);
    expect(find.textContaining('locked'), findsNothing);
  });

  testWidgets('asks no re-check question, however long ago the last tick '
      'was', (tester) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 60), step(1)],
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.reconfirmed, isEmpty);
  });
}
