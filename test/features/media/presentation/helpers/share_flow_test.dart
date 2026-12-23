import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/media_share_helper.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_file_picker_platform.dart';

class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = [];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

MediaItem _video(String id) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: MediaType.video,
  sourceType: MediaSourceType.localFile,
  originalFilename: '$id.mov',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

typedef _Prepare =
    Future<SharePreparation> Function(
      void Function(VideoShareProgress) onProgress,
      ColorEncodeCancel cancel,
      int Function() backgroundEntries,
    );

/// Issue #3521: the share flow's dialogs around preparing the files.
void main() {
  final platform = _FakeSharePlatform();
  late SharePlatform original;

  setUpAll(() {
    original = SharePlatform.instance;
    SharePlatform.instance = platform;
  });
  tearDownAll(() => SharePlatform.instance = original);
  setUp(platform.calls.clear);

  final corrected = XFile('/t/v1.mp4', name: 'v1.mp4');
  final originalFile = XFile('/t/v2.mov', name: 'v2.mov');

  Future<void> pumpHost(
    WidgetTester tester, {
    required _Prepare prepare,
    bool showVideoProgress = true,
    bool systemStopsEncodes = true,
    List<MediaItem>? items,
    List<MediaItem>? originalsAsked,
    List<XFile>? originals,
    int? requested,
    ValueChanged<bool>? onResult,
    Object? originalsError,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final shared = await runShareFlow(
                  context,
                  showVideoProgress: showVideoProgress,
                  systemStopsEncodes: systemStopsEncodes,
                  requested: requested,
                  prepare: prepare,
                  originals: (failed) async {
                    originalsAsked?.addAll(failed);
                    if (originalsError != null) throw originalsError;
                    return originals ?? [originalFile];
                  },
                );
                onResult?.call(shared);
              },
              child: const Text('SHARE'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('SHARE'));
    await tester.pump();
  }

  testWidgets('a share with no video to correct keeps the spinner', (
    tester,
  ) async {
    final gate = Completer<SharePreparation>();
    await pumpHost(
      tester,
      showVideoProgress: false,
      prepare: (_, _, _) => gate.future,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Preparing video'), findsNothing);
    gate.complete(
      ShareReady(files: [corrected], failedVideos: [], correctedCopies: []),
    );
    await tester.pumpAndSettle();
    expect(platform.calls.single.files, [corrected]);
  });

  testWidgets('a corrected video share shows progress with percentage', (
    tester,
  ) async {
    final gate = Completer<SharePreparation>();
    late void Function(VideoShareProgress) report;
    await pumpHost(
      tester,
      prepare: (onProgress, _, _) {
        report = onProgress;
        return gate.future;
      },
    );
    report(const VideoShareProgress(index: 1, total: 1, fraction: 0.25));
    await tester.pump();
    expect(find.text('Preparing video'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    gate.complete(
      ShareReady(files: [corrected], failedVideos: [], correctedCopies: []),
    );
    await tester.pumpAndSettle();
    expect(find.text('Preparing video'), findsNothing);
    expect(platform.calls.single.files, [corrected]);
  });

  testWidgets('two corrected videos show 2 of 2', (tester) async {
    final gate = Completer<SharePreparation>();
    late void Function(VideoShareProgress) report;
    await pumpHost(
      tester,
      prepare: (onProgress, _, _) {
        report = onProgress;
        return gate.future;
      },
    );
    report(const VideoShareProgress(index: 2, total: 2));
    await tester.pump();
    expect(find.text('Preparing video 2 of 2'), findsOneWidget);
    gate.complete(const ShareCancelled());
    await tester.pumpAndSettle();
  });

  testWidgets('Cancel opens no share sheet and shows no error', (tester) async {
    late ColorEncodeCancel token;
    await pumpHost(
      tester,
      prepare: (_, cancel, _) async {
        token = cancel;
        await cancel.whenCancelled;
        return const ShareCancelled();
      },
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(token.isCancelled, isTrue);
    expect(platform.calls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Preparing video'), findsNothing);
    expect(find.text('SHARE'), findsOneWidget);
  });

  testWidgets('Back during preparation cancels and keeps the page', (
    tester,
  ) async {
    late ColorEncodeCancel token;
    await pumpHost(
      tester,
      prepare: (_, cancel, _) async {
        token = cancel;
        await cancel.whenCancelled;
        return const ShareCancelled();
      },
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(token.isCancelled, isTrue);
    expect(find.text('SHARE'), findsOneWidget);
    expect(platform.calls, isEmpty);
  });

  testWidgets('Share original shares the original beside prepared files', (
    tester,
  ) async {
    final asked = <MediaItem>[];
    final failed = _video('v2');
    await pumpHost(
      tester,
      originalsAsked: asked,
      prepare: (_, _, _) async => ShareReady(
        files: [corrected],
        failedVideos: [failed],
        correctedCopies: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't apply the color correction"), findsOneWidget);
    expect(
      find.text('This video can still be shared without it.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Share original'));
    await tester.pumpAndSettle();
    expect(asked, [failed]);
    expect(platform.calls.single.files, [corrected, originalFile]);
  });

  testWidgets('several failures say how many', (tester) async {
    await pumpHost(
      tester,
      prepare: (_, _, _) async => ShareReady(
        files: [],
        failedVideos: [_video('a'), _video('b')],
        correctedCopies: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('2 videos can still be shared without it.'),
      findsOneWidget,
    );
  });

  testWidgets('the failure dialog Cancel shares nothing', (tester) async {
    await pumpHost(
      tester,
      prepare: (_, _, _) async => ShareReady(
        files: [corrected],
        failedVideos: [_video('v2')],
        correctedCopies: [],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(platform.calls, isEmpty);
    expect(find.text("Couldn't apply the color correction"), findsNothing);
  });

  testWidgets('interrupted shows the background message', (tester) async {
    await pumpHost(
      tester,
      prepare: (_, _, _) async => const ShareInterrupted(),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Preparing the video stopped when Submersion went into the '
        'background. Share again to start over.',
      ),
      findsOneWidget,
    );
    expect(platform.calls, isEmpty);
  });

  testWidgets('on desktop, hiding the window is not a background trip', (
    tester,
  ) async {
    final gate = Completer<void>();
    late int Function() trips;
    await pumpHost(
      tester,
      systemStopsEncodes: false,
      prepare: (_, _, backgroundEntries) async {
        trips = backgroundEntries;
        await gate.future;
        return const ShareCancelled();
      },
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(trips(), 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('leaving the foreground is reported to the preparation', (
    tester,
  ) async {
    final gate = Completer<void>();
    late int Function() trips;
    await pumpHost(
      tester,
      prepare: (_, _, backgroundEntries) async {
        trips = backgroundEntries;
        await gate.future;
        return const ShareCancelled();
      },
    );
    expect(trips(), 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(trips(), 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    gate.complete();
    await tester.pumpAndSettle();
  });

  /// Issue #3606: share_plus takes no files on Linux, so they are saved to a
  /// folder the diver picks.
  group('where the share sheet takes no files', () {
    late Directory dir;
    late Directory target;
    late MockFilePickerPlatform picker;
    late FilePickerPlatform originalPicker;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('share_flow_save');
      target = Directory(p.join(dir.path, 'to'))..createSync();
      originalPicker = FilePickerPlatform.instance;
      picker = MockFilePickerPlatform()..directoryPathResult = target.path;
      FilePickerPlatform.instance = picker;
      debugCanShareFiles = false;
    });
    tearDown(() {
      applyGlobalTestDefaults();
      FilePickerPlatform.instance = originalPicker;
      dir.deleteSync(recursive: true);
    });

    File temp(String name) => File(p.join(dir.path, 'from', name))
      ..createSync(recursive: true)
      ..writeAsStringSync(name);

    List<String> saved() =>
        target.listSync().map((e) => p.basename(e.path)).toList()..sort();

    /// Copying is real IO, so each slice of real time is followed by a pump
    /// that delivers what completed in it.
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('the files are copied to the picked folder', (tester) async {
      bool? result;
      final photo = temp('a.jpg');
      final copy = temp('b.mp4');
      await pumpHost(
        tester,
        showVideoProgress: false,
        requested: 2,
        onResult: (r) => result = r,
        prepare: (_, _, _) async => ShareReady(
          files: [XFile(photo.path), XFile(copy.path)],
          failedVideos: [],
          correctedCopies: [copy],
        ),
      );
      await settle(tester, () => result != null);
      expect(result, isTrue);
      expect(saved(), ['a.jpg', 'b.mp4']);
      expect(platform.calls, isEmpty);
      expect(picker.lastDirectoryDialogTitle, 'Save to a folder');
      expect(find.text('Saved'), findsOneWidget);
      // Nothing reads the temp copies after the save, corrected or not.
      expect(copy.existsSync(), isFalse);
      expect(photo.existsSync(), isFalse);
    });

    // The picker does not block the app, so the same item can be shared
    // again, to the same temp path, while one is open.
    testWidgets('a save is not touched by another of the same item', (
      tester,
    ) async {
      final results = <bool>[];
      final firstPick = Completer<void>();
      Future<SharePreparation> prepare(String content) async {
        final copy = temp('a.mp4')..writeAsStringSync(content);
        return ShareReady(
          files: [XFile(copy.path)],
          failedVideos: [],
          correctedCopies: [copy],
        );
      }

      var content = 'first';
      await pumpHost(
        tester,
        showVideoProgress: false,
        onResult: results.add,
        prepare: (_, _, _) => prepare(content),
      );
      picker.directoryPickGate = firstPick.future;
      await settle(tester, () => picker.directoryPicks == 1);

      content = 'second';
      final secondPick = Completer<void>();
      picker.directoryPickGate = secondPick.future;
      await tester.tap(find.text('SHARE'));
      await settle(tester, () => picker.directoryPicks == 2);

      firstPick.complete();
      await settle(tester, () => results.length == 1);
      secondPick.complete();
      await settle(tester, () => results.length == 2);

      expect(results, [true, true]);
      expect(
        {for (final f in target.listSync()) File(f.path).readAsStringSync()},
        {'first', 'second'},
      );
      // Nothing is left of either save.
      expect(Directory(p.join(dir.path, 'from')).listSync(), isEmpty);
    });

    testWidgets('an original that cannot be had says so and leaves no copy', (
      tester,
    ) async {
      bool? result;
      final copy = temp('v1.mp4');
      await pumpHost(
        tester,
        originalsError: const FileSystemException('disk full'),
        onResult: (r) => result = r,
        prepare: (_, _, _) async => ShareReady(
          files: [XFile(copy.path)],
          failedVideos: [_video('v2')],
          correctedCopies: [copy],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share original'));
      await settle(tester, () => result != null);
      expect(result, isFalse);
      expect(find.textContaining('disk full'), findsOneWidget);
      expect(picker.directoryPicks, 0);
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('a page closed while the files are prepared opens no picker '
        'and leaves no copy', (tester) async {
      final gate = Completer<SharePreparation>();
      bool? result;
      final photo = temp('a.jpg');
      await pumpHost(
        tester,
        showVideoProgress: false,
        onResult: (r) => result = r,
        prepare: (_, _, _) => gate.future,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete(
        ShareReady(
          files: [XFile(photo.path)],
          failedVideos: [],
          correctedCopies: [],
        ),
      );
      await settle(tester, () => result != null);
      expect(result, isFalse);
      expect(picker.directoryPicks, 0);
      expect(photo.existsSync(), isFalse);
    });

    testWidgets('items that could not be had are counted in the message', (
      tester,
    ) async {
      bool? result;
      await pumpHost(
        tester,
        showVideoProgress: false,
        requested: 3,
        onResult: (r) => result = r,
        prepare: (_, _, _) async => ShareReady(
          files: [XFile(temp('a.jpg').path)],
          failedVideos: [],
          correctedCopies: [],
        ),
      );
      await settle(tester, () => result != null);
      expect(result, isTrue);
      expect(find.text('Saved\nExported: 1. Skipped: 2.'), findsOneWidget);
    });

    testWidgets('cancelling the folder picker shows no message', (
      tester,
    ) async {
      bool? result;
      final copy = temp('b.mp4');
      picker.directoryPathResult = null;
      await pumpHost(
        tester,
        showVideoProgress: false,
        onResult: (r) => result = r,
        prepare: (_, _, _) async => ShareReady(
          files: [XFile(copy.path)],
          failedVideos: [],
          correctedCopies: [copy],
        ),
      );
      await settle(tester, () => result != null);
      expect(result, isFalse);
      expect(picker.directoryPicks, 1);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('SHARE'), findsOneWidget);
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('a folder that cannot be written says so', (tester) async {
      bool? result;
      final copy = temp('b.mp4');
      picker.directoryPathResult = p.join(dir.path, 'missing');
      await pumpHost(
        tester,
        showVideoProgress: false,
        onResult: (r) => result = r,
        prepare: (_, _, _) async => ShareReady(
          files: [XFile(copy.path)],
          failedVideos: [],
          correctedCopies: [copy],
        ),
      );
      await settle(tester, () => result != null);
      expect(result, isFalse);
      expect(find.textContaining("Couldn't save: "), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      expect(find.text('SHARE'), findsOneWidget);
      expect(copy.existsSync(), isFalse);
    });

    for (final (outcome, folder, message) in [
      ('a save', 'to', 'Saved'),
      ('a failed save', 'missing', "Couldn't save: "),
    ]) {
      testWidgets('$outcome is said after the page that asked has closed', (
        tester,
      ) async {
        final answered = Completer<void>();
        final open = ValueNotifier(true);
        addTearDown(open.dispose);
        picker
          ..directoryPickGate = answered.future
          ..directoryPathResult = p.join(dir.path, folder);
        final photo = temp('a.jpg');
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: open,
                builder: (_, shown, _) => !shown
                    ? const SizedBox.shrink()
                    : Builder(
                        builder: (context) => TextButton(
                          onPressed: () async {
                            result = await runShareFlow(
                              context,
                              showVideoProgress: false,
                              prepare: (_, _, _) async => ShareReady(
                                files: [XFile(photo.path)],
                                failedVideos: [],
                                correctedCopies: [],
                              ),
                              originals: (_) async => [],
                            );
                          },
                          child: const Text('SHARE'),
                        ),
                      ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('SHARE'));
        await settle(tester, () => picker.directoryPicks > 0);
        open.value = false;
        await tester.pump();
        expect(find.text('SHARE'), findsNothing);

        answered.complete();
        await settle(tester, () => result != null);
        expect(find.textContaining(message), findsOneWidget);
      });
    }

    testWidgets('a video that could not be corrected is saved as the original '
        'once the diver agrees', (tester) async {
      bool? result;
      final asked = <MediaItem>[];
      final failed = _video('v2');
      await pumpHost(
        tester,
        originalsAsked: asked,
        originals: [XFile(temp('v2.mov').path)],
        onResult: (r) => result = r,
        prepare: (_, _, _) async =>
            ShareReady(files: [], failedVideos: [failed], correctedCopies: []),
      );
      await tester.pumpAndSettle();
      expect(picker.directoryPicks, 0);
      await tester.tap(find.text('Share original'));
      await settle(tester, () => result != null);
      expect(asked, [failed]);
      expect(result, isTrue);
      expect(saved(), ['v2.mov']);
    });
  });
}
