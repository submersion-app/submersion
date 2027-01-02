import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/services/incoming_file_handler.dart';
import 'package:submersion/shared/services/shared_file_unreadable_exception.dart';

/// UDDF XML content recognised by the format detector.
final _uddfBytes = Uint8List.fromList(
  '<?xml version="1.0"?><uddf version="3.2.0"></uddf>'.codeUnits,
);

/// A real Seacraft ENC3 recording (005.DAT.csv) -- a route, not a dive log.
final _encBytes = File(
  'test/fixtures/nav_tracks/seacraft_enc3_short.csv',
).readAsBytesSync();

/// A Suunto app JSON export, handed to the Suunto importer (#1445).
final _suuntoJsonBytes = Uint8List.fromList(
  '{"DeviceLog":{"Header":{"ActivityType":51}}}'.codeUnits,
);

/// PNG magic bytes -- not a supported dive-log format.
final _pngBytes = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
]);

void main() {
  late ProviderContainer container;
  late UniversalImportNotifier notifier;

  setUp(() {
    container = ProviderContainer();
    notifier = container.read(universalImportNotifierProvider.notifier);
  });

  tearDown(() {
    container.dispose();
  });

  group('handleIncomingFile', () {
    test(
      'routes a native plan by extension before generic JSON detection',
      () async {
        final result = await handleIncomingFile(
          bytes: Uint8List.fromList('{"not":"a dive log"}'.codeUnits),
          fileName: 'received.SUBPLAN',
          currentPath: '/planning',
          notifier: notifier,
          messenger: null,
        );

        expect(result, IncomingFileOutcome.navigateToPlanImport);
        expect(notifier.state.fileBytes, isNull);
      },
    );

    testWidgets('returns false and shows snackbar when wizard is active', (
      tester,
    ) async {
      late ScaffoldMessengerState messenger;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = await handleIncomingFile(
        bytes: _uddfBytes,
        fileName: 'dive.uddf',
        currentPath: '/transfer/import-wizard',
        notifier: notifier,
        messenger: messenger,
      );

      expect(result, IncomingFileOutcome.none);
    });

    test('a .subbuddy file is a buddy card, never an import (#3728)', () async {
      final result = await handleIncomingFile(
        bytes: Uint8List.fromList('{"v":1,"i":"x","n":"Sam"}'.codeUnits),
        fileName: 'Sam Rivera.subbuddy',
        currentPath: '/transfer/import-wizard',
        notifier: notifier,
        messenger: null,
        isImportRunning: () => true,
      );

      expect(result, IncomingFileOutcome.buddyCard);
      expect(notifier.state.fileBytes, isNull);
    });

    test('a card file renamed by the sender is still a buddy card', () async {
      final result = await handleIncomingFile(
        bytes: Uint8List.fromList('{"v":1,"i":"x","n":"Sam"}'.codeUnits),
        fileName: 'document.json',
        currentPath: '/dives',
        notifier: notifier,
        messenger: null,
      );

      expect(result, IncomingFileOutcome.buddyCard);
    });

    test('turns a file away while an import runs on alone (#3554)', () async {
      final result = await handleIncomingFile(
        bytes: _uddfBytes,
        fileName: 'dive.uddf',
        currentPath: '/dives',
        notifier: notifier,
        messenger: null,
        isImportRunning: () => true,
      );

      expect(result, IncomingFileOutcome.none);
      // The running import still reads this state; nothing was loaded over it.
      expect(notifier.state.fileBytes, isNull);
    });

    test(
      'treats the Suunto file wizard as a busy import too (#1445)',
      () async {
        final result = await handleIncomingFile(
          bytes: _suuntoJsonBytes,
          fileName: 'nautic.json',
          currentPath: '/transfer/import-file/suunto',
          notifier: notifier,
          messenger: null,
        );

        expect(result, IncomingFileOutcome.none);
        expect(notifier.state.fileBytes, isNull);
        expect(isImportWizardRoute('/transfer/import-wizard'), isTrue);
        expect(isImportWizardRoute('/transfer/import-file/suunto'), isTrue);
        expect(isImportWizardRoute('/transfer'), isFalse);
        // The wizard opened as a nav shortcut (#2936) owns the screen too.
        expect(isImportWizardRoute('/shortcut/import-wizard'), isTrue);
        expect(isImportWizardRoute('/shortcut/gas-blender'), isFalse);
      },
    );

    testWidgets(
      'returns false and shows snackbar for unsupported file format',
      (tester) async {
        late ScaffoldMessengerState messenger;

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                messenger = ScaffoldMessenger.of(context);
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final result = await handleIncomingFile(
          bytes: _pngBytes,
          fileName: 'photo.png',
          currentPath: '/home',
          notifier: notifier,
          messenger: messenger,
        );

        expect(result, IncomingFileOutcome.none);
        // Notifier should be reset after unsupported format.
        expect(notifier.state.currentStep, ImportWizardStep.fileSelection);
        expect(notifier.state.fileBytes, isNull);
      },
    );

    testWidgets('returns true for supported file format', (tester) async {
      late ScaffoldMessengerState messenger;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = await handleIncomingFile(
        bytes: _uddfBytes,
        fileName: 'dive.uddf',
        currentPath: '/home',
        notifier: notifier,
        messenger: messenger,
      );

      expect(result, IncomingFileOutcome.navigateToWizard);
      expect(notifier.state.currentStep, ImportWizardStep.sourceConfirmation);
    });

    testWidgets(
      'returns navigateToNavTrackReview for a Seacraft ENC file without '
      'touching the wizard state',
      (tester) async {
        late ScaffoldMessengerState messenger;

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                messenger = ScaffoldMessenger.of(context);
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final result = await handleIncomingFile(
          bytes: _encBytes,
          fileName: '005.DAT.csv',
          currentPath: '/home',
          notifier: notifier,
          messenger: messenger,
        );

        expect(result, IncomingFileOutcome.navigateToNavTrackReview);
        // The notifier stays reset -- the file never enters the dive
        // import wizard's own state.
        expect(notifier.state.currentStep, ImportWizardStep.fileSelection);
        expect(notifier.state.fileBytes, isNull);
      },
    );

    testWidgets(
      'returns navigateToSuuntoFileImport for a Suunto JSON export without '
      'touching the wizard state (#1445)',
      (tester) async {
        final result = await handleIncomingFile(
          bytes: _suuntoJsonBytes,
          fileName: 'nautic.json',
          currentPath: '/home',
          notifier: notifier,
          messenger: null,
        );

        expect(result, IncomingFileOutcome.navigateToSuuntoFileImport);
        expect(notifier.state.currentStep, ImportWizardStep.fileSelection);
        expect(notifier.state.fileBytes, isNull);
      },
    );

    group('the console\'s own files', () {
      Future<IncomingFileOutcome> receive(String name, Uint8List bytes) =>
          handleIncomingFile(
            bytes: bytes,
            fileName: name,
            currentPath: '/dashboard',
            notifier: notifier,
            messenger: null,
          );

      final dat = Uint8List(36 * 3);

      test('a ZIP of one recording, as Export original files writes, goes '
          'to the route review', () async {
        final bundle = SeacraftEncBundle(routeNumber: '013', dat: dat).encode();
        expect(
          await receive('013.zip', bundle),
          IncomingFileOutcome.navigateToNavTrackReview,
        );
      });

      test(
        'a console NNN.DAT of whole records goes to the route review',
        () async {
          expect(
            await receive('013.DAT', dat),
            IncomingFileOutcome.navigateToNavTrackReview,
          );
        },
      );

      test(
        'another .dat or a ZIP of something else is not taken for one',
        () async {
          expect(
            await receive('dive.dat', dat),
            isNot(IncomingFileOutcome.navigateToNavTrackReview),
          );
          expect(
            await receive('013.DAT', Uint8List(37)),
            isNot(IncomingFileOutcome.navigateToNavTrackReview),
          );
          final other = SeacraftEncBundle(
            routeNumber: '013',
            dat: dat,
          ).encode();
          // The same archive bytes, but the recording renamed away in both
          // the local and the central header.
          final renamed = Uint8List.fromList(other);
          var at = String.fromCharCodes(renamed).indexOf('013.DAT');
          while (at >= 0) {
            renamed.setRange(at, at + 7, 'NOT.TXT'.codeUnits);
            at = String.fromCharCodes(renamed).indexOf('013.DAT');
          }
          expect(
            await receive('logs.zip', renamed),
            isNot(IncomingFileOutcome.navigateToNavTrackReview),
          );
          // Dive logs that happen to hold a recording are dive logs.
          final logs = Archive()
            ..add(ArchiveFile.bytes('013.DAT', dat))
            ..add(ArchiveFile.bytes('dive.uddf', _uddfBytes));
          expect(
            await receive('logs.zip', ZipEncoder().encodeBytes(logs)),
            isNot(IncomingFileOutcome.navigateToNavTrackReview),
          );
        },
      );
    });

    test('works with null messenger', () async {
      final result = await handleIncomingFile(
        bytes: _uddfBytes,
        fileName: 'dive.uddf',
        currentPath: '/transfer/import-wizard',
        notifier: notifier,
        messenger: null,
      );

      // Returns false (wizard active) without crashing on null messenger.
      expect(result, IncomingFileOutcome.none);
    });

    test('resets notifier before loading file', () async {
      // Pre-populate state.
      notifier.setPendingSourceOverride(SourceApp.subsurface);

      await handleIncomingFile(
        bytes: _uddfBytes,
        fileName: 'dive.uddf',
        currentPath: '/home',
        notifier: notifier,
        messenger: null,
      );

      // Pending override should be cleared by reset().
      expect(notifier.state.pendingSourceOverride, isNull);
    });

    test('uses custom snackbar messages when provided', () async {
      final result = await handleIncomingFile(
        bytes: _pngBytes,
        fileName: 'photo.png',
        currentPath: '/home',
        notifier: notifier,
        messenger: null,
        unsupportedFileMessage: 'Custom unsupported message',
      );

      expect(result, IncomingFileOutcome.none);
    });
  });

  // Plain tests, not testWidgets: loading reads the files through dart:io,
  // whose futures never complete under testWidgets' fake async zone.
  group('handleIncomingFiles', () {
    test('splits native planner documents from wizard batches', () async {
      final split = splitSubplanPaths(const [
        'one.subplan',
        'dive.uddf',
        'TWO.SUBPLAN',
      ]);
      expect(split.subplans, ['one.subplan', 'TWO.SUBPLAN']);
      expect(split.others, ['dive.uddf']);
    });

    test('turns files away while an import runs on alone (#3554)', () async {
      final result = await handleIncomingFiles(
        paths: [p.join(Directory.systemTemp.path, 'a.uddf')],
        currentPath: '/dives',
        notifier: notifier,
        messenger: null,
        isImportRunning: () => true,
      );

      expect(result, isFalse);
      expect(notifier.state.files, isEmpty);
    });

    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('incoming_files_');
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    Future<List<String>> writeUddfFiles(int count) async {
      return [
        for (var i = 0; i < count; i++)
          await () async {
            final path = p.join(tempDir.path, 'dive_$i.uddf');
            await File(path).writeAsBytes(_uddfBytes);
            return path;
          }(),
      ];
    }

    test('loads every file into the wizard as one batch', () async {
      final paths = await writeUddfFiles(2);

      final result = await handleIncomingFiles(
        paths: paths,
        currentPath: '/dives',
        notifier: notifier,
        messenger: null,
      );

      expect(result, isTrue);
      final state = container.read(universalImportNotifierProvider);
      expect(state.isBatch, isTrue);
      expect(state.files.map((f) => f.name), ['dive_0.uddf', 'dive_1.uddf']);
    });

    // A testWidgets case is safe here: the wizard check returns before any
    // file is read, so no dart:io future is left waiting on fake async.
    testWidgets('tells the diver to finish the open import first', (
      tester,
    ) async {
      late ScaffoldMessengerState messenger;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );

      final result = await handleIncomingFiles(
        paths: const ['a.fit', 'b.fit'],
        currentPath: '/transfer/import-wizard/review',
        notifier: notifier,
        messenger: messenger,
        wizardActiveMessage: 'Finish the open import first',
      );
      await tester.pump();

      expect(result, isFalse);
      expect(find.text('Finish the open import first'), findsOneWidget);
    });

    test('refuses while an import is already in progress', () async {
      final paths = await writeUddfFiles(2);

      final result = await handleIncomingFiles(
        paths: paths,
        currentPath: '/transfer/import-wizard',
        notifier: notifier,
        messenger: null,
      );

      expect(result, isFalse);
      expect(container.read(universalImportNotifierProvider).files, isEmpty);
    });
  });

  group('reportIncomingFileError', () {
    Future<ScaffoldMessengerState> pumpMessenger(WidgetTester tester) async {
      late ScaffoldMessengerState messenger;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return messenger;
    }

    final missing = p.join('data', 'user', '0', 'other.app', 'route.csv');

    testWidgets('says the file could not be read when nothing was readable', (
      tester,
    ) async {
      final messenger = await pumpMessenger(tester);

      reportIncomingFileError(
        SharedFileUnreadableException(
          unreadablePaths: [missing],
          sharedCount: 1,
        ),
        messenger: messenger,
        readFailedMessage: 'Could not read file',
        someUnreadableMessage: (count) => '$count skipped',
      );
      await tester.pump();

      expect(find.text('Could not read file'), findsOneWidget);
      expect(find.text('1 skipped'), findsNothing);
    });

    testWidgets('counts the skipped files when the rest were imported', (
      tester,
    ) async {
      final messenger = await pumpMessenger(tester);

      reportIncomingFileError(
        SharedFileUnreadableException(
          unreadablePaths: [missing, p.join('x', 'b.csv')],
          sharedCount: 5,
        ),
        messenger: messenger,
        readFailedMessage: 'Could not read file',
        someUnreadableMessage: (count) => '$count skipped',
      );
      await tester.pump();

      expect(find.text('2 skipped'), findsOneWidget);
      expect(find.text('Could not read file'), findsNothing);
    });

    testWidgets('counts the skipped files without a localized message', (
      tester,
    ) async {
      final messenger = await pumpMessenger(tester);

      reportIncomingFileError(
        SharedFileUnreadableException(
          unreadablePaths: [missing],
          sharedCount: 2,
        ),
        messenger: messenger,
      );
      await tester.pump();

      expect(
        find.text('1 file(s) could not be read and were skipped'),
        findsOneWidget,
      );
    });

    testWidgets('falls back to the read failure for any other error', (
      tester,
    ) async {
      final messenger = await pumpMessenger(tester);

      reportIncomingFileError(
        Exception('platform channel failed'),
        messenger: messenger,
        readFailedMessage: 'Could not read file',
      );
      await tester.pump();

      expect(find.text('Could not read file'), findsOneWidget);
    });

    testWidgets('renders the localized partial-skip message', (tester) async {
      final messenger = await pumpMessenger(tester);
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      reportIncomingFileError(
        SharedFileUnreadableException(
          unreadablePaths: [missing],
          sharedCount: 3,
        ),
        messenger: messenger,
        readFailedMessage: l10n.dropTarget_error_readFailed,
        someUnreadableMessage: l10n.dropTarget_error_someUnreadable,
      );
      await tester.pump();

      expect(
        find.text('1 file could not be read and was skipped'),
        findsOneWidget,
      );
    });

    test('writes the error and the unreadable path to the log', () async {
      final captured = <LogEntry>[];
      final sub = LoggerService.logStream.listen(captured.add);
      addTearDown(sub.cancel);

      reportIncomingFileError(
        SharedFileUnreadableException(
          unreadablePaths: [missing],
          sharedCount: 1,
        ),
        messenger: null,
      );
      await pumpEventQueue();

      // Nothing reached the debug log either, so a diver had nothing to
      // attach to a bug report (#2689).
      expect(
        captured.where(
          (e) => e.level == LogLevel.warning && e.message.contains(missing),
        ),
        isNotEmpty,
      );
    });
  });
}
