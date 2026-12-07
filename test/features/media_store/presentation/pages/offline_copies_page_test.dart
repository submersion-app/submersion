import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';
import 'package:submersion/features/media_store/presentation/pages/offline_copies_page.dart';

import 'offline_copies_test_support.dart';

const _gib = 1024 * 1024 * 1024;

void main() {
  late FakeOfflineKeeper keeper;
  late FakeFailures failures;

  setUp(() {
    keeper = FakeOfflineKeeper();
    failures = FakeFailures();
  });

  Future<FakeOfflineSettings> pump(
    WidgetTester tester, {
    bool videos = true,
    bool photos = false,
    bool cellular = false,
    int videosKept = 412,
    int videosWanted = 1137,
    int photosKept = 0,
    int photosWanted = 0,
    int videoBytes = 96 * _gib,
    int? videoCopies,
    int strayCopies = 0,
    OfflineCopiesStatus status = const OfflineCopiesStatus(),
    List<KeptCopyFailure> failureList = const [],
    Map<String, MediaItem> items = const {},
    String? store = 'Google Drive',
    // An indeterminate progress bar never settles.
    bool settle = true,
  }) async {
    final settings = FakeOfflineSettings((
      videos: videos,
      photos: photos,
      cellular: cellular,
    ));
    await tester.pumpWidget(
      offlineApp(
        offlineOverrides(
          settings: settings,
          summary: summaryOf(
            videosKept: videosKept,
            videosWanted: videosWanted,
            photosKept: photosKept,
            photosWanted: photosWanted,
            videoBytes: videoBytes,
            videoCopies: videoCopies,
            strayCopies: strayCopies,
            failures: failureList,
          ),
          status: status,
          keeper: keeper,
          failures: failures,
          items: items,
          store: store,
        ),
        const OfflineCopiesPage(),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }
    return settings;
  }

  testWidgets('shows both switches and what each keeps', (tester) async {
    await pump(tester, photosWanted: 20, photosKept: 20, photos: true);

    expect(find.text('Keep videos on this device'), findsOneWidget);
    expect(find.text('Keep photos on this device'), findsOneWidget);
    expect(
      find.text('412 of 1,137 kept, ${formatBytes(96 * _gib)}'),
      findsOneWidget,
    );
    expect(find.text('All 20 kept, ${formatBytes(0)}'), findsOneWidget);
    expect(find.text('Off: downloads wait for Wi-Fi'), findsOneWidget);
  });

  testWidgets('nothing to keep says so', (tester) async {
    await pump(tester, videosKept: 0, videosWanted: 0);

    expect(find.text('Nothing to keep yet'), findsWidgets);
  });

  testWidgets('a download in progress shows its file and a bar', (
    tester,
  ) async {
    await pump(
      tester,
      status: const OfflineCopiesStatus(
        running: true,
        currentName: 'GOPR0042.MP4',
        currentBytes: 340 * 1024 * 1024,
        currentTotal: 900 * 1024 * 1024,
      ),
    );

    expect(
      find.text(
        'Downloading GOPR0042.MP4, ${formatBytes(340 * 1024 * 1024)} of '
        '${formatBytes(900 * 1024 * 1024)}',
      ),
      findsOneWidget,
    );
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(340 / 900, 0.001));
  });

  testWidgets('before its size is known a download shows only its name', (
    tester,
  ) async {
    await pump(
      tester,
      status: const OfflineCopiesStatus(
        running: true,
        currentName: 'GOPR0042.MP4',
        currentBytes: 0,
      ),
      settle: false,
    );

    expect(find.text('Downloading GOPR0042.MP4'), findsOneWidget);
  });

  testWidgets('low storage names the free space', (tester) async {
    await pump(
      tester,
      status: const OfflineCopiesStatus(
        hold: KeeperHold.lowStorage,
        freeBytes: 3 * _gib,
      ),
    );

    expect(
      find.text('Paused: ${formatBytes(3 * _gib)} free on this device'),
      findsOneWidget,
    );
  });

  testWidgets('no store names the store to connect', (tester) async {
    await pump(
      tester,
      status: const OfflineCopiesStatus(hold: KeeperHold.noStore),
    );

    expect(
      find.text('Connect Google Drive on this device to keep copies'),
      findsOneWidget,
    );
  });

  testWidgets('the keep-open hint shows while a backlog remains', (
    tester,
  ) async {
    await pump(tester);

    expect(
      find.textContaining('Downloads run while Submersion'),
      findsOneWidget,
    );
  });

  testWidgets('the keep-open hint goes once little remains', (tester) async {
    await pump(tester, videosKept: 1130);

    expect(find.textContaining('Downloads run while Submersion'), findsNothing);
  });

  testWidgets('failures are counted, listed and retried', (tester) async {
    await pump(
      tester,
      failureList: [
        failureOf('h1', KeptCopyErrorKind.notFound),
        failureOf('h2', KeptCopyErrorKind.transient),
      ],
      items: {
        'media-h1': MediaItem(
          id: 'media-h1',
          mediaType: MediaType.video,
          sourceType: MediaSourceType.platformGallery,
          originalFilename: 'GOPR0001.MP4',
          takenAt: DateTime(2026, 3, 14, 10),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      },
    );

    expect(find.text("2 couldn't download"), findsOneWidget);
    await tester.tap(find.text("2 couldn't download"));
    await tester.pumpAndSettle();

    expect(find.text('GOPR0001.MP4'), findsOneWidget);
    expect(find.textContaining('Not in the cloud copy'), findsOneWidget);
    expect(find.textContaining("Couldn't connect"), findsOneWidget);
    expect(find.textContaining('Mar 14, 2026'), findsOneWidget);

    await tester.tap(find.text('Retry').first);
    await tester.pumpAndSettle();
    expect(failures.calls, ['retry h1']);
    expect(keeper.calls, contains('reconcile'));

    await tester.tap(find.text('Retry all'));
    await tester.pumpAndSettle();
    expect(failures.calls, contains('retryAll'));
  });

  testWidgets('one failure reads in the singular', (tester) async {
    await pump(
      tester,
      failureList: [failureOf('h1', KeptCopyErrorKind.hashMismatch)],
    );

    expect(find.text("1 couldn't download"), findsOneWidget);
  });

  testWidgets('turning videos off asks first, and removes on confirm', (
    tester,
  ) async {
    final settings = await pump(tester);

    await tester.tap(find.text('Keep videos on this device'));
    await tester.pumpAndSettle();
    expect(find.text('Remove kept videos?'), findsOneWidget);
    expect(find.textContaining('Removes 412 copies'), findsOneWidget);
    expect(find.textContaining('They stay in Google Drive'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(settings.calls, ['videos false']);
    expect(keeper.calls, ['remove video']);
  });

  testWidgets('turning videos off asks about copies the counts leave out', (
    tester,
  ) async {
    // Copies kept from another store's rows count as none of what the
    // attached store wants, but turning the switch off removes them.
    final settings = await pump(
      tester,
      videosKept: 0,
      videosWanted: 0,
      videoCopies: 2,
      strayCopies: 1,
    );

    await tester.tap(find.text('Keep videos on this device'));
    await tester.pumpAndSettle();

    expect(find.text('Remove kept videos?'), findsOneWidget);
    expect(find.textContaining('Removes 3 copies'), findsOneWidget);
    expect(settings.calls, isEmpty);
  });

  testWidgets('cancelling the switch-off changes nothing', (tester) async {
    final settings = await pump(tester);

    await tester.tap(find.text('Keep videos on this device'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(settings.calls, isEmpty);
    expect(keeper.calls, isEmpty);
  });

  testWidgets('turning a switch on needs no confirmation', (tester) async {
    final settings = await pump(tester, photosWanted: 5);

    await tester.tap(find.text('Keep photos on this device'));
    await tester.pumpAndSettle();

    expect(settings.calls, ['photos true']);
  });

  testWidgets('Remove offline copies removes everything and turns both off', (
    tester,
  ) async {
    final settings = await pump(
      tester,
      photos: true,
      photosKept: 3,
      photosWanted: 3,
    );

    await tester.scrollUntilVisible(find.text('Remove offline copies'), 100);
    await tester.tap(find.text('Remove offline copies'));
    await tester.pumpAndSettle();
    expect(find.text('Remove offline copies?'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(keeper.calls, ['removeAll']);
    expect(settings.calls, ['videos false', 'photos false']);
  });

  testWidgets('fits a narrow phone with a long name and a huge library', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pump(
      tester,
      photos: true,
      videosKept: 9000,
      videosWanted: 15000,
      photosKept: 14000,
      photosWanted: 15000,
      failureList: [failureOf('h1', KeptCopyErrorKind.transient)],
      status: OfflineCopiesStatus(
        running: true,
        currentName: '${'A' * 56}.MP4',
        currentBytes: 1,
        currentTotal: 2,
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
