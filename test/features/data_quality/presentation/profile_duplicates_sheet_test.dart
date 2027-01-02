import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/data/services/profile_duplicate_merge_service.dart';
import 'package:submersion/features/data_quality/presentation/widgets/dive_identity_label.dart';
import 'package:submersion/features/data_quality/presentation/widgets/profile_duplicates_sheet.dart';

import '../../../helpers/test_app.dart';

ProfileDuplicatePair _pair(int n, {int placement = 0}) => ProfileDuplicatePair(
  keepDiveId: 'keep$n',
  mergeDiveId: 'merge$n',
  mergeComputer: 'Nerd 2',
  clockDifference: Duration(minutes: n == 1 ? 68 : 0),
  meanDepthDifference: 0.3,
  placementSeconds: placement,
);

/// The overview before a bulk merge (issue #6392).
void main() {
  late List<ProfileDuplicatePair>? ran;
  late Completer<ProfileDuplicateMergeResult> gate;
  late bool closed;
  late bool divesReloading;
  late ProfileDuplicateMergeResult? result;

  /// What the dives give when the sheet checks them again.
  late List<ProfileDuplicatePair?> Function(List<ProfileDuplicatePair>) now;

  setUp(() {
    now = (pairs) => pairs;
    result = null;
    ran = null;
    closed = false;
    divesReloading = false;
  });

  Future<void> open(WidgetTester tester, int pairs) async {
    // In the test's own zone, or completing it would not reach the sheet.
    gate = Completer();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showProfileDuplicatesSheet(
                context,
                pairs: [for (var i = 1; i <= pairs; i++) _pair(i)],
                identityOf: (id) => divesReloading
                    ? null
                    : DiveIdentityLabel(headline: 'Dive $id'),
                formatDepth: (m) => '$m m',
                recheck: (pairs) async => now(pairs),
                run: (chosen, _) {
                  ran = chosen;
                  return gate.future;
                },
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('names both dives, the clocks and the depth difference', (
    tester,
  ) async {
    await open(tester, 2);
    expect(find.text('Dive keep1'), findsOneWidget);
    expect(find.textContaining('Nerd 2 · Dive merge1'), findsOneWidget);
    expect(find.textContaining('Clocks 1h 8m apart'), findsOneWidget);
    expect(find.textContaining('Clocks agree'), findsOneWidget);
    expect(find.textContaining('0.3 m mean'), findsNWidgets(2));
  });

  testWidgets('merges only the ticked pairs and stays open meanwhile', (
    tester,
  ) async {
    await open(tester, 2);
    expect(find.text('2 of 2 selected'), findsOneWidget);
    await tester.tap(find.text('Dive keep2'));
    await tester.pump();
    await tester.tap(find.text('Merge 1 dive'));
    await tester.pump();
    expect([for (final p in ran!) p.keepDiveId], ['keep1']);

    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(closed, isFalse);
    gate.complete(
      const ProfileDuplicateMergeResult(merged: [], failed: 0, snapshots: []),
    );
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets('the diver can keep the other dive of a pair', (tester) async {
    await open(tester, 2);
    await tester.tap(find.byTooltip('Keep the other dive').first);
    await tester.pump();
    expect(find.text('Nerd 2 · Dive merge1'), findsOneWidget);
    expect(find.textContaining('Adds Dive keep1'), findsOneWidget);
    expect(find.text('Dive keep2'), findsOneWidget);
    expect(find.text('2 of 2 selected'), findsOneWidget);

    await tester.tap(find.text('Merge 2 dives'));
    await tester.pump();
    expect([for (final p in ran!) p.keepDiveId], ['merge1', 'keep2']);
    expect([for (final p in ran!) p.mergeDiveId], ['keep1', 'merge2']);
    // The run has its pairs: nothing left to swap.
    final button = tester.widget<IconButton>(find.byType(IconButton).first);
    expect(button.onPressed, isNull);
    gate.complete(
      const ProfileDuplicateMergeResult(merged: [], failed: 0, snapshots: []),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('swapping a pair leaves its tick as it is', (tester) async {
    await open(tester, 2);
    await tester.tap(find.text('Dive keep1'));
    await tester.pump();
    await tester.tap(find.byTooltip('Keep the other dive').first);
    await tester.pump();
    expect(find.text('1 of 2 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Keep the other dive').first);
    await tester.pump();
    expect(find.text('Dive keep1'), findsOneWidget);
  });

  testWidgets('keeps naming the dives while the run rewrites them', (
    tester,
  ) async {
    await open(tester, 2);
    divesReloading = true;
    await tester.tap(find.text('Merge 2 dives'));
    await tester.pump();
    expect(find.text('Dive keep1'), findsOneWidget);
    expect(find.textContaining('Dive merge1'), findsOneWidget);
    gate.complete(
      const ProfileDuplicateMergeResult(merged: [], failed: 0, snapshots: []),
    );
    await tester.pumpAndSettle();
  });

  const changed = 'Some of these dives changed while the list was open.';

  testWidgets('a pair that changed meanwhile is shown again, not merged', (
    tester,
  ) async {
    await open(tester, 3);
    now = (_) => [_pair(1), _pair(2, placement: 600), null];
    await tester.tap(find.text('Merge 3 dives'));
    await tester.pumpAndSettle();
    expect(ran, isNull);
    expect(closed, isFalse);
    expect(find.textContaining(changed), findsOneWidget);
    expect(find.text('Dive keep3'), findsNothing);
    // Only the changed pair lost its tick.
    expect(find.text('1 of 2 selected'), findsOneWidget);

    now = (pairs) => pairs;
    await tester.scrollUntilVisible(
      find.text('Dive keep2'),
      100,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('Dive keep2'));
    await tester.pump();
    await tester.tap(find.text('Merge 2 dives'));
    await tester.pump();
    expect(ran, [_pair(1), _pair(2, placement: 600)]);
    gate.complete(
      const ProfileDuplicateMergeResult(merged: [], failed: 0, snapshots: []),
    );
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets('a change to a pair left out does not stop the run', (
    tester,
  ) async {
    await open(tester, 2);
    await tester.tap(find.text('Dive keep2'));
    await tester.pump();
    now = (_) => [_pair(1), null];
    await tester.tap(find.text('Merge 1 dive'));
    await tester.pump();
    expect(ran, [_pair(1)]);
    gate.complete(
      const ProfileDuplicateMergeResult(merged: [], failed: 0, snapshots: []),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('with no pair left it closes, nothing merged', (tester) async {
    await open(tester, 2);
    now = (_) => [null, null];
    await tester.tap(find.text('Merge 2 dives'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(ran, isNull);
    expect(result!.merged, isEmpty);
    expect(result!.failed, 0);
  });

  testWidgets('the notice is in view after a long list was scrolled', (
    tester,
  ) async {
    await open(tester, 120);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    now = (pairs) => [_pair(1, placement: 600), ...pairs.skip(1)];
    await tester.tap(find.text('Merge 120 dives'));
    await tester.pumpAndSettle();
    expect(find.textContaining(changed).hitTestable(), findsOneWidget);
  });

  testWidgets('a sheet removed during the run still gives the result', (
    tester,
  ) async {
    await open(tester, 2);
    final navigator = Navigator.of(tester.element(find.byType(BottomSheet)));
    await tester.tap(find.text('Merge 2 dives'));
    await tester.pump();
    expect(ran, hasLength(2));
    // Past PopScope, as a page change that takes the sheet with it.
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(BottomSheet), findsNothing);
    expect(closed, isFalse);

    final done = ProfileDuplicateMergeResult(
      merged: [_pair(1), _pair(2)],
      failed: 0,
      snapshots: const [],
    );
    gate.complete(done);
    await tester.pumpAndSettle();
    expect(result, same(done));
  });

  testWidgets('covers the navigation bar around the page that opens it', (
    tester,
  ) async {
    var tabTaps = 0;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Column(
          children: [
            Expanded(
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (context) => TextButton(
                    onPressed: () => showProfileDuplicatesSheet(
                      context,
                      pairs: [_pair(1)],
                      identityOf: (_) => null,
                      formatDepth: (m) => '$m m',
                      recheck: (pairs) async => pairs,
                      run: (_, _) =>
                          Completer<ProfileDuplicateMergeResult>().future,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
            TextButton(onPressed: () => tabTaps++, child: const Text('Sites')),
          ],
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge 1 dive'));
    await tester.pump();
    await tester.tap(find.text('Sites'), warnIfMissed: false);
    await tester.pump();
    expect(tabTaps, 0);
  });

  testWidgets('Cancel closes it and merges nothing', (tester) async {
    await open(tester, 2);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(ran, isNull);
  });

  testWidgets('with nothing ticked there is nothing to confirm', (
    tester,
  ) async {
    await open(tester, 2);
    await tester.tap(find.text('2 of 2 selected'));
    await tester.pump();
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    await tester.tap(find.text('0 of 2 selected'));
    await tester.pump();
    expect(find.text('Merge 2 dives'), findsOneWidget);
  });

  testWidgets('a hundred pairs fit a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, 120);
    expect(tester.takeException(), isNull);
    expect(find.text('Merge 120 dives'), findsOneWidget);
  });
}
