import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/scan_results_dialog.dart';

import '../support/media_widget_harness.dart';

/// The trip Scan's results with photos on the trip itself (issue #1746): the
/// off-dive photos are a group the diver can keep on the trip, and stored
/// trip photos that now fall in a dive are offered as a move.
void main() {
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 4, 12, 10),
    diveNumber: 41,
  );

  AssetInfo asset(String id) => AssetInfo(
    id: id,
    type: AssetType.image,
    createDateTime: DateTime(2026, 4, 12, 19),
    width: 300,
    height: 200,
  );

  MediaItem tripRow(String id) => MediaItem(
    id: id,
    tripId: 'T',
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026, 4, 12, 10, 20),
    createdAt: DateTime.utc(2026, 4, 12),
    updatedAt: DateTime.utc(2026, 4, 12),
  );

  Future<ScanDialogResult?> Function() pump(
    WidgetTester tester,
    ScanResult result,
  ) {
    ScanDialogResult? popped;
    var done = false;
    return () async {
      if (!done) {
        tester.view.physicalSize = const Size(600, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          await mediaTestApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async => popped = await showScanResultsDialog(
                      context: context,
                      scanResult: result,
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
        done = true;
      }
      return popped;
    };
  }

  final withBoth = ScanResult(
    matchedByDive: {
      dive: [asset('a1'), asset('a2')],
    },
    unmatched: [asset('u1'), asset('u2'), asset('u3')],
    alreadyLinkedCount: 0,
  );

  testWidgets('off-dive photos are a ticked group and the warning is gone', (
    tester,
  ) async {
    await pump(tester, withBoth)();

    expect(find.text('Not during a dive'), findsOneWidget);
    expect(find.textContaining('could not be matched'), findsNothing);
    final tile = tester.widget<CheckboxListTile>(
      find.ancestor(
        of: find.text('Not during a dive'),
        matching: find.byType(CheckboxListTile),
      ),
    );
    expect(tile.value, isTrue);
  });

  testWidgets('with no dives the off-dive group starts unticked', (
    tester,
  ) async {
    await pump(
      tester,
      ScanResult(
        matchedByDive: const {},
        unmatched: [asset('u1')],
        alreadyLinkedCount: 0,
        tripHasDives: false,
      ),
    )();

    final tile = tester.widget<CheckboxListTile>(
      find.ancestor(
        of: find.text('Not during a dive'),
        matching: find.byType(CheckboxListTile),
      ),
    );
    expect(tile.value, isFalse);
    expect(find.text('Link'), findsOneWidget);
  });

  testWidgets('the link button counts dive, trip and moved photos', (
    tester,
  ) async {
    await pump(
      tester,
      ScanResult(
        matchedByDive: withBoth.matchedByDive,
        unmatched: withBoth.unmatched,
        alreadyLinkedCount: 0,
        movable: {
          dive: [tripRow('m1')],
        },
      ),
    )();

    expect(find.text('Link 6 photos'), findsOneWidget);
    expect(find.textContaining('Move 1 trip photo'), findsOneWidget);
  });

  testWidgets('confirming returns tripPhotos and moves', (tester) async {
    final read = pump(
      tester,
      ScanResult(
        matchedByDive: withBoth.matchedByDive,
        unmatched: withBoth.unmatched,
        alreadyLinkedCount: 0,
        movable: {
          dive: [tripRow('m1')],
        },
      ),
    );
    await read();
    await tester.tap(find.text('Link 6 photos'));
    await tester.pumpAndSettle();

    final result = (await read())!;
    expect(result.confirmed, isTrue);
    expect(result.selectedPhotos[dive], hasLength(2));
    expect(result.tripPhotos.map((a) => a.id), ['u1', 'u2', 'u3']);
    expect(result.moves, {'m1': dive});
  });

  testWidgets('unticking the off-dive group keeps them off the trip', (
    tester,
  ) async {
    final read = pump(tester, withBoth);
    await read();
    await tester.tap(find.text('Not during a dive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link 2 photos'));
    await tester.pumpAndSettle();

    expect((await read())!.tripPhotos, isEmpty);
  });
}
