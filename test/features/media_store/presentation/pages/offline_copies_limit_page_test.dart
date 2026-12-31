import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';
import 'package:submersion/features/media_store/presentation/pages/offline_copies_page.dart';

import 'offline_copies_test_support.dart';

const _gib = 1024 * 1024 * 1024;

/// A limit still being read from the device.
class _LoadingLimit extends FakeOfflineLimit {
  _LoadingLimit() : super(null);

  @override
  Future<int?> build() => Completer<int?>().future;
}

/// The storage limit on the Offline page (issue #5443, the diver's
/// follow-up).
void main() {
  late FakeOfflineKeeper keeper;
  late FakeOfflineLimit limit;

  Future<void> pump(
    WidgetTester tester, {
    int? current,
    OfflineCopiesStatus status = const OfflineCopiesStatus(),
    int videosKept = 10,
    int videosWanted = 30,
  }) async {
    keeper = FakeOfflineKeeper();
    limit = FakeOfflineLimit(current);
    await tester.pumpWidget(
      offlineApp(
        offlineOverrides(
          settings: FakeOfflineSettings((
            videos: true,
            photos: false,
            cellular: false,
          )),
          summary: summaryOf(
            videosKept: videosKept,
            videosWanted: videosWanted,
            videoBytes: 4 * _gib,
          ),
          status: status,
          keeper: keeper,
          limit: limit,
        ),
        const OfflineCopiesPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openLimit(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('Storage limit'), 100);
    await tester.tap(find.text('Storage limit'));
    await tester.pumpAndSettle();
  }

  testWidgets('with no limit the row says so', (tester) async {
    await pump(tester);

    await tester.scrollUntilVisible(find.text('Storage limit'), 100);
    expect(find.text('No limit'), findsOneWidget);
  });

  testWidgets('the row says nothing of the limit until it has loaded', (
    tester,
  ) async {
    await tester.pumpWidget(
      offlineApp(
        offlineOverrides(
          settings: FakeOfflineSettings((
            videos: true,
            photos: false,
            cellular: false,
          )),
          limit: _LoadingLimit(),
        ),
        const OfflineCopiesPage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Storage limit'), findsOneWidget);
    expect(find.text('No limit'), findsNothing);
  });

  testWidgets('a set limit shows its size', (tester) async {
    await pump(tester, current: 10 * _gib);

    await tester.scrollUntilVisible(find.text('Storage limit'), 100);
    expect(find.text('10 GB'), findsOneWidget);
  });

  testWidgets('a typed size is saved in GB', (tester) async {
    await pump(tester);
    await openLimit(tester);

    expect(find.textContaining('Keeps the newest'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '25');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(limit.calls, [25 * _gib]);
  });

  testWidgets('a size out of range says so and saves nothing', (tester) async {
    await pump(tester);
    await openLimit(tester);

    for (final typed in ['0', '-3', '2.5', 'ten', '100001']) {
      await tester.enterText(find.byType(TextField), typed);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a whole number from 1 to 100,000'),
        findsOneWidget,
        reason: typed,
      );
    }
    expect(limit.calls, isEmpty);
  });

  testWidgets('No limit removes the limit', (tester) async {
    await pump(tester, current: 10 * _gib);
    await openLimit(tester);

    await tester.tap(find.widgetWithText(TextButton, 'No limit'));
    await tester.pumpAndSettle();

    expect(limit.calls, [null]);
  });

  testWidgets('lowering it below what is kept asks first', (tester) async {
    await pump(tester, current: 50 * _gib);
    keeper.preview = (count: 3, bytes: 2 * _gib);
    await openLimit(tester);

    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Lower the storage limit?'), findsOneWidget);
    expect(find.textContaining('Removes 3 copies'), findsOneWidget);
    expect(limit.calls, isEmpty);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(limit.calls, [5 * _gib]);
  });

  testWidgets('cancelling the lower limit keeps the old one', (tester) async {
    await pump(tester, current: 50 * _gib);
    keeper.preview = (count: 3, bytes: 2 * _gib);
    await openLimit(tester);
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(limit.calls, isEmpty);
  });

  testWidgets('raising it asks nothing', (tester) async {
    await pump(tester, current: 5 * _gib);
    await openLimit(tester);

    await tester.enterText(find.byType(TextField), '50');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(keeper.calls, isEmpty);
    expect(limit.calls, [50 * _gib]);
  });

  testWidgets('reaching the limit says how far back copies go', (tester) async {
    await pump(
      tester,
      current: 5 * _gib,
      status: OfflineCopiesStatus(
        limitReached: true,
        keptBackTo: DateTime(2024, 3, 3),
        outsideLimit: 20,
      ),
    );

    expect(
      find.textContaining('Storage limit reached: copies back to'),
      findsOneWidget,
    );
    expect(find.textContaining('Google Drive'), findsWidgets);
  });

  testWidgets('items larger than the whole limit are counted', (tester) async {
    await pump(
      tester,
      current: _gib,
      status: const OfflineCopiesStatus(tooLarge: 2, outsideLimit: 2),
    );

    expect(
      find.textContaining('2 items are larger than the whole limit'),
      findsOneWidget,
    );
  });

  testWidgets('a reached limit and a skipped item both show', (tester) async {
    await pump(
      tester,
      current: _gib,
      status: OfflineCopiesStatus(
        limitReached: true,
        keptBackTo: DateTime(2024, 3, 3),
        tooLarge: 1,
        outsideLimit: 20,
      ),
    );

    expect(find.textContaining('copies back to'), findsOneWidget);
    expect(
      find.textContaining('1 item is larger than the whole limit'),
      findsOneWidget,
    );
  });

  testWidgets('items outside the limit are not counted as left to keep', (
    tester,
  ) async {
    await pump(
      tester,
      current: 5 * _gib,
      videosKept: 10,
      videosWanted: 30,
      status: const OfflineCopiesStatus(limitReached: true, outsideLimit: 20),
    );

    expect(find.textContaining('Downloads run while'), findsNothing);
  });
}
