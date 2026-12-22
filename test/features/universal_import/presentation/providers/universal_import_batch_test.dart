// Drives the notifier's multi-file batch paths end-to-end: multi-select
// picker, folder pick, drag-and-drop load, and the batch parse/merge/dedup
// flow (`confirmSource` -> `_parseBatch`) against a real in-memory database.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_step_failure.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/picked_import_file.dart';
import 'package:submersion/features/universal_import/data/services/batch_parse_service.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_file_picker_platform.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A fake file picker whose results are scripted by the test.
class _FakeFilePicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  List<String>? nextPickPaths;
  String? nextDirectory;

  /// When set, the next pick returns these path-less handles instead, the
  /// way a browser hands over a pick.
  List<PlatformFile>? nextPickHandles;

  /// When set, every pick and directory request throws it instead.
  Object? failWith;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (failWith case final error?) throw error;
    if (nextPickHandles case final handles?) return handles;
    final paths = nextPickPaths;
    if (paths == null) return const [];
    return [
      for (final path in paths) FakePlatformFile(path, name: p.basename(path)),
    ];
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (failWith case final error?) throw error;
    final paths = nextPickPaths;
    if (paths == null || paths.isEmpty) return null;
    return FakePlatformFile(paths.first, name: p.basename(paths.first));
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (failWith case final error?) throw error;
    return nextDirectory;
  }
}

final _en = lookupAppLocalizations(const Locale('en'));
final _de = lookupAppLocalizations(const Locale('de'));

/// Batch parse service that simulates the user cancelling right after the
/// first file parsed: file 0 comes back [ImportFileStatus.parsed], the rest
/// stay pending, and the payloads are NOT surfaced (mirroring the real
/// service, which discards partial payloads on cancel).
class _CancelAfterFirstParseService extends BatchParseService {
  const _CancelAfterFirstParseService();

  @override
  Future<BatchParseResult> parseAll(
    List<PickedImportFile> files, {
    void Function(int current, int total)? onProgress,
    ImportCancellationToken? cancelToken,
  }) async {
    final updated = [
      files.first.copyWith(status: ImportFileStatus.parsed, diveCount: 3),
      ...files.skip(1),
    ];
    return BatchParseResult(parsed: const [], files: updated, cancelled: true);
  }
}

const _uddfA = '''<uddf version="3.2.1">
  <profiledata>
    <repetitiongroup id="rg">
      <dive id="A1">
        <informationbeforedive><datetime>2024-01-15T10:00:00</datetime></informationbeforedive>
        <informationafterdive><greatestdepth>30.0</greatestdepth><diveduration>2400.0</diveduration></informationafterdive>
        <samples><waypoint><divetime>0.0</divetime><depth>0.0</depth></waypoint><waypoint><divetime>60.0</divetime><depth>10.0</depth></waypoint></samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>''';

const _uddfB = '''<uddf version="3.2.1">
  <profiledata>
    <repetitiongroup id="rg">
      <dive id="B1">
        <informationbeforedive><datetime>2024-03-20T09:00:00</datetime></informationbeforedive>
        <informationafterdive><greatestdepth>18.0</greatestdepth><diveduration>1800.0</diveduration></informationafterdive>
        <samples><waypoint><divetime>0.0</divetime><depth>0.0</depth></waypoint><waypoint><divetime>60.0</divetime><depth>8.0</depth></waypoint></samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>''';

void main() {
  late ProviderContainer container;
  late UniversalImportNotifier notifier;
  late _FakeFilePicker picker;
  late FilePickerPlatform originalPicker;
  late Directory tmp;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // The surfacing pressure rule reads settings. The real notifier loads
        // from the database asynchronously and would outlive this container.
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
    );
    notifier = container.read(universalImportNotifierProvider.notifier);
    originalPicker = FilePickerPlatform.instance;
    picker = _FakeFilePicker();
    FilePickerPlatform.instance = picker;
    tmp = await Directory.systemTemp.createTemp('bulk_batch_test');
  });

  tearDown(() async {
    FilePickerPlatform.instance = originalPicker;
    container.dispose();
    await tearDownTestDatabase();
    await tmp.delete(recursive: true);
  });

  Future<String> writeFile(String name, String contents) async {
    final f = File('${tmp.path}/$name');
    await f.writeAsString(contents);
    return f.path;
  }

  group('pickFiles', () {
    test('single selection keeps the classic single-file flow', () async {
      final path = await writeFile('a.uddf', _uddfA);
      picker.nextPickPaths = [path];

      await notifier.pickFiles();

      expect(notifier.state.files, hasLength(1));
      expect(notifier.state.isBatch, isFalse);
      expect(notifier.state.currentStep, ImportWizardStep.sourceConfirmation);
      expect(notifier.state.fileName, 'a.uddf');
    });

    test('multi selection enters the batch triage flow', () async {
      final a = await writeFile('a.uddf', _uddfA);
      final b = await writeFile('b.uddf', _uddfB);
      picker.nextPickPaths = [a, b];

      await notifier.pickFiles();

      expect(notifier.state.isBatch, isTrue);
      expect(notifier.state.files, hasLength(2));
      expect(notifier.state.currentStep, ImportWizardStep.sourceConfirmation);
      expect(notifier.state.detectionResult, isNotNull);
    });

    test('cancelled picker leaves no files', () async {
      picker.nextPickPaths = null;
      await notifier.pickFiles();
      expect(notifier.state.files, isEmpty);
      expect(notifier.state.isLoading, isFalse);
    });

    test('a failing picker is reported with its cause', () async {
      picker.failWith = StateError('picker gone');

      await notifier.pickFiles();

      expect(
        notifier.state.error,
        _en.universalImport_error_pickFailed('Bad state: picker gone'),
      );
      expect(notifier.state.isLoading, isFalse);
    });
  });

  group('pickFiles reading picks in memory, as on the web (#5439)', () {
    late ProviderContainer webContainer;
    late UniversalImportNotifier webNotifier;

    PlatformFile handle(String name, String contents) =>
        FakePlatformFile.contentUri(
          Uri.parse('blob:test/$name'),
          name: name,
          bytes: Uint8List.fromList(contents.codeUnits),
        );

    setUp(() async {
      final prefs = await SharedPreferences.getInstance();
      webContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          universalImportNotifierProvider.overrideWith(
            (ref) => UniversalImportNotifier(ref, readPicksInMemory: true),
          ),
        ],
      );
      webNotifier = webContainer.read(universalImportNotifierProvider.notifier);
    });

    tearDown(() => webContainer.dispose());

    test('a single path-less pick is detected from its bytes', () async {
      picker.nextPickHandles = [handle('log.uddf', _uddfA)];

      await webNotifier.pickFiles();

      expect(webNotifier.state.error, isNull);
      expect(webNotifier.state.isBatch, isFalse);
      expect(webNotifier.state.fileName, 'log.uddf');
      expect(webNotifier.state.files.single.path, isNull);
      expect(webNotifier.state.files.single.bytes, isNotEmpty);
      expect(
        webNotifier.state.currentStep,
        ImportWizardStep.sourceConfirmation,
      );
    });

    test(
      'several path-less picks enter batch triage with their bytes',
      () async {
        picker.nextPickHandles = [
          handle('a.uddf', _uddfA),
          handle('b.uddf', _uddfB),
        ];

        await webNotifier.pickFiles();

        expect(webNotifier.state.error, isNull);
        expect(webNotifier.state.isBatch, isTrue);
        expect(
          webNotifier.state.files.map((f) => f.status),
          everyElement(ImportFileStatus.pending),
        );
        for (final file in webNotifier.state.files) {
          expect(file.path, isNull);
          expect(file.bytes, isNotEmpty);
        }
      },
    );
  });

  group('pickAdditionalFile', () {
    test('reads the pick through the handle and advances to mapping', () async {
      final path = await writeFile('extra.uddf', _uddfB);
      picker.nextPickPaths = [path];

      await notifier.pickAdditionalFile();

      expect(notifier.state.additionalFileName, 'extra.uddf');
      expect(
        notifier.state.additionalFileBytes,
        isNotEmpty,
        reason:
            'file_picker 12 has no withData, so the bytes come from '
            'readAsBytes() on the handle -- which is also the only route '
            'that works for a SAF pick with no local path',
      );
      expect(notifier.state.currentStep, ImportWizardStep.fieldMapping);
      expect(notifier.state.isLoading, isFalse);
    });

    test('a cancelled pick leaves the step and file alone', () async {
      picker.nextPickPaths = null;

      await notifier.pickAdditionalFile();

      expect(notifier.state.additionalFileBytes, isNull);
      expect(notifier.state.additionalFileName, isNull);
      expect(notifier.state.isLoading, isFalse);
    });

    test('a failing pick is reported with its cause', () async {
      picker.failWith = StateError('picker gone');

      await notifier.pickAdditionalFile();

      expect(
        notifier.state.error,
        _en.universalImport_error_additionalFilePickFailed(
          'Bad state: picker gone',
        ),
      );
      expect(notifier.state.additionalFileBytes, isNull);
    });
  });

  group('confirmSource batch parse', () {
    test('parses, merges, and advances to review', () async {
      final a = await writeFile('a.uddf', _uddfA);
      final b = await writeFile('b.uddf', _uddfB);
      picker.nextPickPaths = [a, b];
      await notifier.pickFiles();

      await notifier.confirmSource();

      expect(notifier.state.currentStep, ImportWizardStep.review);
      final payload = notifier.state.payload;
      expect(payload, isNotNull);
      expect(payload!.metadata['batchFileCount'], 2);
      // Two distinct dives selected by default.
      expect(notifier.state.selectionFor(ImportEntityType.dives), hasLength(2));
    });

    test('a batch of only-excluded files ends in an error', () async {
      final a = await writeFile('a.csv', 'Date,Depth\n2024-01-01,30\n');
      final b = await writeFile('b.csv', 'Date,Depth\n2024-01-02,20\n');
      picker.nextPickPaths = [a, b];
      await notifier.pickFiles();

      // The failure is raised, not just recorded: the wizard has to know the
      // step failed or it advances to a review with nothing in it.
      await expectLater(
        notifier.confirmSource(),
        throwsA(isA<ImportStepFailure>()),
      );

      expect(notifier.state.error, _en.universalImport_error_noDataInFiles);
      expect(notifier.state.currentStep, isNot(ImportWizardStep.review));
      // Detection is cleared so the Confirm Source step's Next gate goes false
      // -- there is no payload to advance to.
      expect(notifier.state.detectionResult, isNull);
    });

    test('cancel resets already-parsed files to pending', () async {
      // Wire a service that reports file 0 parsed then a cancel. The parsed
      // payload is not retained anywhere, and parseAll skips non-pending files,
      // so leaving file 0 as "parsed" would silently drop it from a re-run.
      final prefs = await SharedPreferences.getInstance();
      final cancelContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          universalImportNotifierProvider.overrideWith(
            (ref) => UniversalImportNotifier(
              ref,
              batchParseService: const _CancelAfterFirstParseService(),
            ),
          ),
        ],
      );
      addTearDown(cancelContainer.dispose);
      final cancelNotifier = cancelContainer.read(
        universalImportNotifierProvider.notifier,
      );

      final a = await writeFile('a.uddf', _uddfA);
      final b = await writeFile('b.uddf', _uddfB);
      await cancelNotifier.loadFilesFromPaths([a, b]);
      expect(cancelNotifier.state.isBatch, isTrue);

      // The step ends in a cancel, not quietly: returning would let the wizard
      // advance onto the Map Fields step with no payload behind it.
      await expectLater(
        cancelNotifier.confirmSource(),
        throwsA(isA<ImportStepCancelled>()),
      );

      // Cancel stays on the confirm/triage step and never advances to review.
      expect(
        cancelNotifier.state.currentStep,
        ImportWizardStep.sourceConfirmation,
      );
      expect(cancelNotifier.state.isLoading, isFalse);
      // No file is left in `parsed`; a re-run starts truly clean.
      expect(
        cancelNotifier.state.files.any(
          (f) => f.status == ImportFileStatus.parsed,
        ),
        isFalse,
      );
      expect(cancelNotifier.state.files.first.status, ImportFileStatus.pending);
      expect(cancelNotifier.state.files.first.diveCount, 0);
    });
  });

  group('pickFolder', () {
    test('folder with multiple importable files enters batch', () async {
      await writeFile('a.uddf', _uddfA);
      await writeFile('b.uddf', _uddfB);
      picker.nextDirectory = tmp.path;

      await notifier.pickFolder();

      expect(notifier.state.isBatch, isTrue);
      expect(notifier.state.files.length, greaterThanOrEqualTo(2));
    });

    test('folder with a single importable file is single-file flow', () async {
      await writeFile('only.uddf', _uddfA);
      picker.nextDirectory = tmp.path;

      await notifier.pickFolder();

      expect(notifier.state.isBatch, isFalse);
      expect(notifier.state.files, hasLength(1));
      expect(notifier.state.currentStep, ImportWizardStep.sourceConfirmation);
    });

    test('cancelled folder pick leaves no files', () async {
      picker.nextDirectory = null;
      await notifier.pickFolder();
      expect(notifier.state.files, isEmpty);
      expect(notifier.state.isLoading, isFalse);
    });

    test('folder with no importable files sets an error', () async {
      await writeFile('notes.txt', 'hello');
      picker.nextDirectory = tmp.path;

      await notifier.pickFolder();

      expect(notifier.state.error, _en.universalImport_error_noFilesInFolder);
      expect(notifier.state.files, isEmpty);
    });

    test(
      'a folder that cannot be scanned is reported with its cause',
      () async {
        picker.failWith = StateError('no access');

        await notifier.pickFolder();

        expect(
          notifier.state.error,
          _en.universalImport_error_folderScanFailed('Bad state: no access'),
        );
        expect(notifier.state.isLoading, isFalse);
      },
    );

    test('the folder error follows the language setting', () async {
      final prefs = await SharedPreferences.getInstance();
      final germanContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          localeProvider.overrideWithValue('de'),
        ],
      );
      addTearDown(germanContainer.dispose);
      final german = germanContainer.read(
        universalImportNotifierProvider.notifier,
      );
      await writeFile('notes.txt', 'hello');
      picker.nextDirectory = tmp.path;

      await german.pickFolder();

      expect(german.state.error, _de.universalImport_error_noFilesInFolder);
    });
  });

  group('loadFilesFromPaths (drag-and-drop)', () {
    test('loads multiple files and marks external', () async {
      final a = await writeFile('a.uddf', _uddfA);
      final b = await writeFile('b.uddf', _uddfB);

      await notifier.loadFilesFromPaths([a, b]);

      expect(notifier.state.isBatch, isTrue);
      expect(notifier.state.wasLoadedExternally, isTrue);
      expect(notifier.state.currentStep, ImportWizardStep.sourceConfirmation);
    });
  });

  group('ZIP intake', () {
    Uint8List buildZip(Map<String, List<int>> entries) {
      final archive = Archive();
      for (final entry in entries.entries) {
        archive.addFile(
          ArchiveFile(entry.key, entry.value.length, entry.value),
        );
      }
      return Uint8List.fromList(ZipEncoder().encode(archive));
    }

    List<int> zxuBytes(String start) =>
        ('FSH|^~<>{}|OCI201^^|ZXU|20240613080000|\n'
                'ZRH|^~<>{}||98765|MSWG|ThM|C|BAR|L|\n'
                'ZDH|1|1|I|Q1S|$start|28.0||FO2|\n'
                'ZDP{\n|0.00|0.0|1.00|\n|1.00|10.0|||||||||\n|2.00|0.5|||||||||\nZDP}\n'
                'ZDT|1|1|10.0|||\n')
            .codeUnits;

    test(
      'a dropped DiveCloud zip fans out into a batch with photos indexed',
      () async {
        final zipPath = '${tmp.path}/divecloud_export.zip';
        await File(zipPath).writeAsBytes(
          buildZip({
            'a_20240612093000_1.zxu': zxuBytes('20240612093000'),
            'a_20240612093000_1_photo.jpg': [1, 2, 3],
            'b_20240613100000_2.zxu': zxuBytes('20240613100000'),
          }),
        );

        await notifier.loadFilesFromPaths([zipPath]);

        final state = notifier.state;
        expect(state.files, hasLength(2));
        expect(
          state.files.every((f) => f.detection.format == ImportFormat.danDl7),
          isTrue,
        );
        expect(state.photoPathsByBaseName['a_20240612093000_1'], hasLength(1));
        expect(state.wasLoadedExternally, isTrue);
      },
    );

    test(
      'a zip with a single dive file routes to the single-file flow',
      () async {
        final zipPath = '${tmp.path}/single.zip';
        await File(
          zipPath,
        ).writeAsBytes(buildZip({'only_dive.zxu': zxuBytes('20240612093000')}));

        await notifier.loadFilesFromPaths([zipPath]);

        final state = notifier.state;
        expect(state.files, hasLength(1));
        expect(state.isBatch, isFalse);
        // Single-file flow keeps bytes in memory for the parse step.
        expect(state.fileBytes, isNotNull);
        expect(state.detectionResult?.format, ImportFormat.danDl7);
      },
    );

    test('loadFileFromBytes expands zip bytes from a share intent', () async {
      final bytes = buildZip({
        'x_1.zxu': zxuBytes('20240612093000'),
        'y_2.zxu': zxuBytes('20240613100000'),
      });

      final detection = await notifier.loadFileFromBytes(
        bytes,
        'shared_export.zip',
      );

      final state = notifier.state;
      expect(state.files, hasLength(2));
      expect(detection.format, ImportFormat.danDl7);
      expect(state.wasLoadedExternally, isTrue);
    });

    test(
      'loadFileFromBytes opens a shared Garmin Connect export ZIP',
      () async {
        final fit = File(
          p.join('test', 'dives', '005_oc-trimix-two-deco-gases.fit'),
        ).readAsBytesSync();
        final bytes = buildZip({'21874512345_ACTIVITY.fit': fit});

        final detection = await notifier.loadFileFromBytes(
          bytes,
          '21874512345.zip',
        );

        expect(detection.format, ImportFormat.fit);
        expect(notifier.state.error, isNull);
        expect(notifier.state.files.single.name, '21874512345_ACTIVITY.fit');
      },
    );

    // A navigation console's files are a route, not dive logs (issue
    // #5586): the wizard hands them to the route review as a whole, the
    // way the rest of the app takes them.
    final consoleDat = List<int>.filled(36 * 4, 0);

    test(
      'a console bundle ZIP stays whole and is handed off as a route',
      () async {
        final zipPath = p.join(tmp.path, '013.zip');
        await File(zipPath).writeAsBytes(
          buildZip({
            '013.DAT': consoleDat,
            '013.LOC': List<int>.filled(16, 1),
            '__MACOSX/._013.DAT': [0],
          }),
        );

        await notifier.loadFilesFromPaths([zipPath]);

        final state = notifier.state;
        expect(state.files.single.name, '013.zip');
        expect(state.detectionResult?.format, ImportFormat.navTrack);
        expect(state.currentStep, ImportWizardStep.fileSelection);
        expect(state.fileBytes, isNotNull);
      },
    );

    test('a console recording is handed off as a route', () async {
      final datPath = p.join(tmp.path, '013.DAT');
      await File(datPath).writeAsBytes(consoleDat);

      await notifier.loadFilesFromPaths([datPath]);

      expect(notifier.state.detectionResult?.format, ImportFormat.navTrack);
      expect(notifier.state.currentStep, ImportWizardStep.fileSelection);
    });

    test(
      'a zip of dive logs that holds a console recording still expands',
      () async {
        final zipPath = p.join(tmp.path, 'logs.zip');
        await File(zipPath).writeAsBytes(
          buildZip({
            'x_1.zxu': zxuBytes('20240612093000'),
            'y_2.zxu': zxuBytes('20240613100000'),
            '013.DAT': consoleDat,
          }),
        );

        await notifier.loadFilesFromPaths([zipPath]);

        // Someone's archive, not a route: its dive logs are imported, and a
        // recording without its other files is left out like any stray file.
        final files = notifier.state.files;
        expect(files, hasLength(2));
        expect(
          files.every((f) => f.detection.format == ImportFormat.danDl7),
          isTrue,
        );
      },
    );

    test('loadFileFromBytes keeps a shared console bundle whole', () async {
      final bytes = buildZip({'013.DAT': consoleDat});

      final detection = await notifier.loadFileFromBytes(bytes, '013.zip');

      expect(detection.format, ImportFormat.navTrack);
      expect(notifier.state.fileName, '013.zip');
      expect(notifier.state.fileBytes, bytes);
    });

    test('a zip with nothing importable reports an error', () async {
      final bytes = buildZip({
        'readme.txt': [65, 66],
      });
      final detection = await notifier.loadFileFromBytes(bytes, 'junk.zip');
      final state = notifier.state;
      expect(detection.format, ImportFormat.unknown);
      expect(state.error, _en.universalImport_error_noFilesInArchive);
      expect(detection.warnings, [_en.universalImport_error_noFilesInArchive]);
    });

    test('a shared archive that cannot be read is reported', () async {
      // A ZIP signature over garbage: detected as a ZIP, fails to decode.
      final bytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3, 4]);

      final detection = await notifier.loadFileFromBytes(bytes, 'broken.zip');

      final error = notifier.state.error;
      expect(error, startsWith(_en.universalImport_error_loadFailed('')));
      expect(error, contains('FormatException'));
      expect(detection.format, ImportFormat.unknown);
      expect(detection.warnings, [error]);
    });

    group('an archive with nothing importable', () {
      Future<String> writeJunkZip() async {
        final zipPath = '${tmp.path}/junk.zip';
        await File(zipPath).writeAsBytes(
          buildZip({
            'readme.txt': [65, 66],
          }),
        );
        return zipPath;
      }

      test('is reported when picked', () async {
        picker.nextPickPaths = [await writeJunkZip()];

        await notifier.pickFiles();

        expect(
          notifier.state.error,
          _en.universalImport_error_noFilesInArchive,
        );
      });

      test('is reported when dropped', () async {
        await notifier.loadFilesFromPaths([await writeJunkZip()]);

        expect(
          notifier.state.error,
          _en.universalImport_error_noFilesInArchive,
        );
      });

      test('leaves a picked folder with nothing importable', () async {
        await writeJunkZip();
        picker.nextDirectory = tmp.path;

        await notifier.pickFolder();

        expect(notifier.state.error, _en.universalImport_error_noFilesInFolder);
      });
    });

    test(
      'a later non-zip pick clears photos and deletes the prior temp dir',
      () async {
        // First import: a DiveCloud zip populates photos + a temp dir.
        final zipPath = p.join(tmp.path, 'with_photos.zip');
        await File(zipPath).writeAsBytes(
          buildZip({
            'a_1.zxu': zxuBytes('20240612093000'),
            'a_1_photo.jpg': [1, 2, 3],
          }),
        );
        await notifier.loadFilesFromPaths([zipPath]);
        expect(notifier.state.photoPathsByBaseName, isNotEmpty);
        expect(notifier.state.zipTempDirPaths, hasLength(1));
        final tempDir = notifier.state.zipTempDirPaths.single;

        // Second import: a plain (non-zip) file via the picker. pickFiles
        // does not fully reset state, so without the fix the stale photo map
        // would linger and could be misattached to the new dive.
        final plain = await writeFile('plain.uddf', _uddfA);
        picker.nextPickPaths = [plain];
        await notifier.pickFiles();

        expect(
          notifier.state.photoPathsByBaseName,
          isEmpty,
          reason: 'the previous ZIP import\'s photos must not carry over',
        );
        expect(notifier.state.unmatchedPhotoCount, 0);
        expect(notifier.state.zipTempDirPaths, isEmpty);

        // The superseded temp dir is deleted fire-and-forget; the test waits
        // for that deletion itself rather than guessing how long it takes.
        await notifier.pendingTempCleanup;
        expect(Directory(tempDir).existsSync(), isFalse);
      },
    );

    test('reset() deletes tracked temp dirs', () async {
      final zipPath = p.join(tmp.path, 'for_reset.zip');
      await File(
        zipPath,
      ).writeAsBytes(buildZip({'d_1.zxu': zxuBytes('20240612093000')}));
      await notifier.loadFilesFromPaths([zipPath]);
      final tempDir = notifier.state.zipTempDirPaths.single;
      expect(Directory(tempDir).existsSync(), isTrue);

      notifier.reset();

      expect(notifier.state.zipTempDirPaths, isEmpty);
      await notifier.pendingTempCleanup;
      expect(Directory(tempDir).existsSync(), isFalse);
    });

    test('one wait covers a cleanup started while another is still '
        'running', () async {
      Future<String> expandZip(String name) async {
        final zipPath = p.join(tmp.path, name);
        await File(
          zipPath,
        ).writeAsBytes(buildZip({'$name.zxu': zxuBytes('20240612093000')}));
        await notifier.loadFilesFromPaths([zipPath]);
        return notifier.state.zipTempDirPaths.single;
      }

      final first = await expandZip('first.zip');
      // The first folder's deletion is held open until released; the second
      // one reports when it is gone.
      final release = Completer<void>();
      final secondGone = Completer<void>();
      notifier.deleteTempDir = (dir) async {
        if (dir.path == first) await release.future;
        await dir.delete(recursive: true);
        if (dir.path != first) secondGone.complete();
      };

      // The second archive supersedes the first, starting its held cleanup;
      // reset starts the second's while the first is still running.
      final second = await expandZip('second.zip');
      notifier.reset();
      var settled = false;
      unawaited(notifier.pendingTempCleanup.then((_) => settled = true));

      await secondGone.future;
      expect(Directory(second).existsSync(), isFalse);
      expect(Directory(first).existsSync(), isTrue);
      expect(settled, isFalse, reason: 'the first cleanup is still running');

      release.complete();
      await notifier.pendingTempCleanup;
      expect(Directory(first).existsSync(), isFalse);
    });
  });
}
