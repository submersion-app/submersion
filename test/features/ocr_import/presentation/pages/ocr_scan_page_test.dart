import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart' hide Size;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/ocr_import/domain/models/ocr_result.dart';
import 'package:submersion/features/ocr_import/domain/services/ocr_engine.dart';
import 'package:submersion/features/ocr_import/presentation/pages/ocr_scan_page.dart';
import 'package:submersion/core/services/files/image_file_picker.dart';
import 'package:submersion/features/ocr_import/presentation/providers/ocr_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../fixtures/logbook_fixtures.dart';

import '../../../../helpers/mock_file_picker_platform.dart';

class FakeEngine implements OcrEngine {
  final OcrResult result;
  final bool available;

  FakeEngine(this.result, {this.available = true});

  @override
  Future<bool> get isAvailable async => available;

  @override
  Future<OcrResult> recognize(Uint8List imageBytes) async => result;
}

void main() {
  late Directory tmpDir;
  late String photoPath;

  late FilePickerPlatform originalPicker;
  late MockFilePickerPlatform picker;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('ocr_scan_test');
    final file = File(p.join(tmpDir.path, 'page.jpg'));
    await file.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0]);
    photoPath = file.path;

    // file_picker 12's default platform throws UnimplementedError for every
    // method: the real ones ship in the per-platform packages, which do not
    // register in unit tests. The desktop pick path therefore has to be
    // stubbed rather than left to the default.
    originalPicker = FilePickerPlatform.instance;
    picker = MockFilePickerPlatform()
      ..pickFilesResult = [FakePlatformFile(photoPath)];
    FilePickerPlatform.instance = picker;
  });

  tearDown(() async {
    FilePickerPlatform.instance = originalPicker;
    await tmpDir.delete(recursive: true);
  });

  // Taps a button whose handler does real file IO (readAsBytes) and awaits a
  // database-backed provider, both of which only progress inside runAsync in
  // the FakeAsync test zone. Bounded pumps instead of pumpAndSettle: the
  // processing spinner animates until navigation replaces the page.
  //
  // The handler's duration is real wall-clock time and scales with machine
  // load, so a single fixed delay is a race: when it expires early the widget
  // unmounts mid-flight and the handler's `ref` use throws. Wait for the
  // spinner to actually clear instead, with a ceiling so a genuine hang still
  // fails rather than spinning forever.
  Future<void> tapAndProcess(WidgetTester tester, String label) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(label));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    for (var i = 0; i < 100; i++) {
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<({List<Object?> pushedExtras})> pumpScanPage(
    WidgetTester tester, {
    required OcrEngine engine,
    Future<String?> Function(ImageSource)? pickImage,
    bool mobileLayout = false,
  }) async {
    final pushedExtras = <Object?>[];
    final router = GoRouter(
      initialLocation: '/scan',
      routes: [
        GoRoute(
          path: '/scan',
          builder: (context, state) => OcrScanPage(
            pickImageOverride: pickImage,
            forceMobileLayout: mobileLayout,
          ),
        ),
        GoRoute(
          path: '/dives/new',
          builder: (context, state) {
            pushedExtras.add(state.extra);
            return const Scaffold(body: Text('edit page'));
          },
        ),
      ],
    );
    final baseOverrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...baseOverrides,
          ocrEngineProvider.overrideWithValue(engine),
          sitesProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp.router(
          // The assertions read English labels, so the host's locale must
          // not pick another translation.
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (pushedExtras: pushedExtras);
  }

  testWidgets('desktop pick goes through file_picker', (tester) async {
    // No pickImageOverride and not the mobile layout, so `_pick` takes the
    // FilePicker branch -- the one file_picker 12 moved to `pickFile()`.
    // The picker is stubbed in setUp to return the fixture photo.
    final result = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
    );

    await tapAndProcess(tester, 'Choose Photo');

    expect(
      result.pushedExtras,
      hasLength(1),
      reason:
          'the desktop pick must reach OCR and navigate on, exactly as '
          'the overridden path does',
    );
  });

  testWidgets('engine unavailable shows install guidance', (tester) async {
    await pumpScanPage(
      tester,
      engine: FakeEngine(
        const OcrResult(blocks: [], imageSize: Size.zero),
        available: false,
      ),
    );
    expect(find.textContaining('Tesseract'), findsOneWidget);
    expect(find.text('Choose Photo'), findsNothing);
  });

  testWidgets('desktop layout shows a single choose button', (tester) async {
    await pumpScanPage(tester, engine: FakeEngine(padiTrainingMetric()));
    expect(find.text('Choose Photo'), findsOneWidget);
    expect(find.text('Take Photo'), findsNothing);
    expect(find.text('Choose File'), findsNothing);
  });

  testWidgets('mobile layout shows camera, gallery and file buttons', (
    tester,
  ) async {
    await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      mobileLayout: true,
    );
    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Choose Photo'), findsOneWidget);
    expect(find.text('Choose File'), findsOneWidget);
  });

  // Issue #5790: a phone's gallery is the system photo picker, which cannot
  // reach a page scan saved to Downloads, Drive or the Files app.
  testWidgets('a phone scans a page picked from the file browser', (
    tester,
  ) async {
    final sources = <ImageSource>[];
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      mobileLayout: true,
      pickImage: (source) async {
        sources.add(source);
        return null;
      },
    );

    await tapAndProcess(tester, 'Choose File');

    expect(sources, isEmpty, reason: 'image_picker is never opened');
    expect(picker.lastPickType, FileType.custom);
    // The page goes to the native recognizer, which reads no TIFF on
    // Android, so none is offered.
    expect(picker.lastPickAllowedExtensions, kPlatformImageFileExtensions);
    expect(harness.pushedExtras, hasLength(1));
    final prefill = harness.pushedExtras.single! as DivePrefill;
    expect(prefill.photoPath, photoPath);
  });

  testWidgets('successful scan navigates with a populated prefill', (
    tester,
  ) async {
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      pickImage: (source) async => photoPath,
    );
    await tapAndProcess(tester, 'Choose Photo');

    expect(harness.pushedExtras, hasLength(1));
    final prefill = harness.pushedExtras.single! as DivePrefill;
    expect(prefill.maxDepthMeters, closeTo(11.1, 0.001));
    expect(prefill.photoPath, photoPath);
    expect(prefill.importSource, 'ocr');
    expect(find.text('edit page'), findsOneWidget);
  });

  testWidgets('camera path also processes', (tester) async {
    final sources = <ImageSource>[];
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      mobileLayout: true,
      pickImage: (source) async {
        sources.add(source);
        return photoPath;
      },
    );
    await tapAndProcess(tester, 'Take Photo');
    expect(sources, [ImageSource.camera]);
    expect(harness.pushedExtras, hasLength(1));
  });

  testWidgets('empty scan shows notice and still navigates', (tester) async {
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(const OcrResult(blocks: [], imageSize: Size.zero)),
      pickImage: (source) async => photoPath,
    );
    await tapAndProcess(tester, 'Choose Photo');
    expect(find.textContaining("Couldn't read much"), findsOneWidget);
    expect(harness.pushedExtras, hasLength(1));
    final prefill = harness.pushedExtras.single! as DivePrefill;
    expect(prefill.maxDepthMeters, isNull);
    expect(prefill.photoPath, photoPath);
  });

  testWidgets('cancelled pick stays on the page', (tester) async {
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      pickImage: (source) async => null,
    );
    await tapAndProcess(tester, 'Choose Photo');
    expect(harness.pushedExtras, isEmpty);
    expect(find.text('Choose Photo'), findsOneWidget);
  });

  testWidgets('a camera that is denied says so and stays on the page', (
    tester,
  ) async {
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      mobileLayout: true,
      pickImage: (source) async =>
          throw PlatformException(code: 'camera_access_denied'),
    );
    await tapAndProcess(tester, 'Take Photo');
    expect(harness.pushedExtras, isEmpty);
    expect(
      find.text(
        'The camera could not be opened. Please allow camera access in Settings.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failing library pick is not reported as a camera problem', (
    tester,
  ) async {
    await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      mobileLayout: true,
      pickImage: (source) async => throw PlatformException(code: 'read_failed'),
    );
    await tapAndProcess(tester, 'Choose Photo');
    expect(
      find.text(
        'The camera could not be opened. Please allow camera access in Settings.',
      ),
      findsNothing,
    );
    expect(
      find.text('The photo could not be opened. Try another one.'),
      findsOneWidget,
    );
  });

  testWidgets('a file browser that fails says so and stays on the page', (
    tester,
  ) async {
    picker.pickFileError = PlatformException(code: 'unknown_path');
    final harness = await pumpScanPage(
      tester,
      engine: FakeEngine(padiTrainingMetric()),
      mobileLayout: true,
    );

    await tapAndProcess(tester, 'Choose File');

    expect(harness.pushedExtras, isEmpty);
    expect(
      find.text('The photo could not be opened. Try another one.'),
      findsOneWidget,
    );
    expect(find.text('Choose File'), findsOneWidget);
  });
}
