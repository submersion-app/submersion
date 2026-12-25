import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_flow.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_prepare.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/global_test_defaults.dart';

MediaItem _photo(String id) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// The Export with overlays sheet's Save and Share (issue #5143).
void main() {
  Future<({List<List<XFile>> shared, List<List<XFile>> saved})> run(
    WidgetTester tester, {
    required OverlayExportDestination destination,
    required OverlayExportPreparation outcome,
    bool saveSucceeds = true,
    bool saveThrows = false,
    void Function(List<XFile> files)? whileSaving,
  }) async {
    final shared = <List<XFile>>[];
    final saved = <List<XFile>>[];
    late BuildContext ctx;
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ctx = context;
                widgetRef = ref;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    final done = exportWithOverlays(
      ctx,
      widgetRef,
      [_photo('p1')],
      const OverlayExportChoices(),
      destination,
      prepare: (onProgress, cancel, backgroundEntries) async => outcome,
      share: (files, _) async => shared.add(files),
      save: (files) async {
        if (saveThrows) throw StateError('photo library access denied');
        saved.add(files);
        whileSaving?.call(files);
        return saveSucceeds;
      },
    );
    // The export deletes files, which needs real time between pumps.
    var finished = false;
    unawaited(done.whenComplete(() => finished = true));
    for (var i = 0; i < 50 && !finished; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await done;
    await tester.pumpAndSettle();
    return (shared: shared, saved: saved);
  }

  final file = XFile(p.join(Directory.systemTemp.path, 'p1-overlay.jpg'));

  testWidgets('Share hands the files to the share sheet', (tester) async {
    final result = await run(
      tester,
      destination: OverlayExportDestination.share,
      outcome: OverlayExportReady(
        files: [file],
        written: const [],
        failed: 0,
        skipped: 0,
      ),
    );
    expect(result.shared.single.single.path, file.path);
    expect(result.saved, isEmpty);
  });

  testWidgets('Share saves where the share sheet takes no files', (
    tester,
  ) async {
    debugCanShareFiles = false;
    addTearDown(applyGlobalTestDefaults);
    final result = await run(
      tester,
      destination: OverlayExportDestination.share,
      outcome: OverlayExportReady(
        files: [file],
        written: const [],
        failed: 0,
        skipped: 0,
      ),
    );
    expect(result.shared, isEmpty);
    expect(result.saved.single.single.path, file.path);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('Save saves them and says so', (tester) async {
    final result = await run(
      tester,
      destination: OverlayExportDestination.save,
      outcome: OverlayExportReady(
        files: [file],
        written: const [],
        failed: 0,
        skipped: 0,
      ),
    );
    expect(result.saved.single.single.path, file.path);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('skipped and failed items are counted in the message', (
    tester,
  ) async {
    await run(
      tester,
      destination: OverlayExportDestination.save,
      outcome: OverlayExportReady(
        files: [file],
        written: const [],
        failed: 1,
        skipped: 2,
      ),
    );
    expect(find.textContaining('Skipped: 2'), findsOneWidget);
    expect(find.textContaining("Couldn't export: 1"), findsOneWidget);
  });

  testWidgets('nothing to export says so and shares nothing', (tester) async {
    final result = await run(
      tester,
      destination: OverlayExportDestination.share,
      outcome: const OverlayExportReady(
        files: [],
        written: [],
        failed: 0,
        skipped: 1,
      ),
    );
    expect(result.shared, isEmpty);
    expect(find.text('Nothing here can be exported'), findsOneWidget);
  });

  testWidgets('an interrupted export says the app went into the background', (
    tester,
  ) async {
    final result = await run(
      tester,
      destination: OverlayExportDestination.share,
      outcome: const OverlayExportInterrupted(),
    );
    expect(result.shared, isEmpty);
    expect(find.textContaining('background'), findsOneWidget);
  });

  testWidgets('a save that fails says so, not as a share error', (
    tester,
  ) async {
    await run(
      tester,
      destination: OverlayExportDestination.save,
      saveThrows: true,
      outcome: OverlayExportReady(
        files: [file],
        written: const [],
        failed: 0,
        skipped: 0,
      ),
    );
    expect(find.text("Couldn't save the export. Try again."), findsOneWidget);
    expect(find.textContaining('access denied'), findsNothing);
  });

  testWidgets('Back does not close the progress dialog', (tester) async {
    late BuildContext ctx;
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ctx = context;
                widgetRef = ref;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    final gate = Completer<OverlayExportPreparation>();
    final done = exportWithOverlays(
      ctx,
      widgetRef,
      [_photo('p1')],
      const OverlayExportChoices(),
      OverlayExportDestination.share,
      prepare: (onProgress, cancel, entries) => gate.future,
      share: (files, _) async {},
    );
    await tester.pump();
    final popped = await tester.binding.handlePopRoute();
    await tester.pump();
    expect(popped, isTrue);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete(const OverlayExportCancelled());
    await tester.pumpAndSettle();
    await done;
    // The page the export was opened from is still there.
    expect(find.byType(Scaffold), findsOneWidget);
  });

  group('the copies written', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('copies'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<File> copy(WidgetTester tester) async =>
        (await tester.runAsync(() async {
          final f = File(p.join(dir.path, 'v1-overlay.mp4'));
          await f.writeAsString('mp4');
          return f;
        }))!;

    testWidgets('are deleted once saved', (tester) async {
      final written = await copy(tester);
      await run(
        tester,
        destination: OverlayExportDestination.save,
        outcome: OverlayExportReady(
          files: [XFile(written.path)],
          written: [written],
          failed: 0,
          skipped: 0,
        ),
      );
      expect(await tester.runAsync(written.exists), isFalse);
    });

    // The folder picker does not block the app on Linux, so the same item can
    // be exported again, to the same path, while one is being saved.
    testWidgets('of another export of the same item are left alone', (
      tester,
    ) async {
      final written = await copy(tester);
      String? saving;
      await run(
        tester,
        destination: OverlayExportDestination.save,
        whileSaving: (files) {
          written.writeAsStringSync('another export');
          saving = File(files.single.path).readAsStringSync();
        },
        outcome: OverlayExportReady(
          files: [XFile(written.path)],
          written: [written],
          failed: 0,
          skipped: 0,
        ),
      );
      expect(saving, 'mp4');
      expect(written.existsSync(), isTrue);
      expect(dir.listSync(), hasLength(1));
    });

    testWidgets('are deleted when the save is called off', (tester) async {
      final written = await copy(tester);
      await run(
        tester,
        destination: OverlayExportDestination.save,
        saveSucceeds: false,
        outcome: OverlayExportReady(
          files: [XFile(written.path)],
          written: [written],
          failed: 0,
          skipped: 0,
        ),
      );
      expect(await tester.runAsync(written.exists), isFalse);
    });

    testWidgets('are deleted when the save fails', (tester) async {
      final written = await copy(tester);
      await run(
        tester,
        destination: OverlayExportDestination.save,
        saveThrows: true,
        outcome: OverlayExportReady(
          files: [XFile(written.path)],
          written: [written],
          failed: 0,
          skipped: 0,
        ),
      );
      expect(await tester.runAsync(written.exists), isFalse);
    });

    testWidgets('are kept for the share sheet, which reads them later', (
      tester,
    ) async {
      final written = await copy(tester);
      await run(
        tester,
        destination: OverlayExportDestination.share,
        outcome: OverlayExportReady(
          files: [XFile(written.path)],
          written: [written],
          failed: 0,
          skipped: 0,
        ),
      );
      expect(await tester.runAsync(written.exists), isTrue);
    });
  });
}
