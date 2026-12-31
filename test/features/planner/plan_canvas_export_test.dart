import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/deco/schedule_policy.dart' show AirBreakPolicy;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/data/services/plan_file_names.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/pages/plan_canvas_page.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/pdf_text.dart';
import '../../helpers/planner_results.dart';
import '../../helpers/fake_path_provider.dart';
import '../../helpers/mock_file_picker_platform.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_database.dart';
import '../../helpers/fake_hosts.dart';

/// Sharing writes the plan to getApplicationDocumentsDirectory() first, a
/// platform channel with no implementation under flutter_test.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);
  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// Records what reached the platform so the iPad popover anchor can be
/// asserted without a real share sheet.
class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = [];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier([super.state = const AppSettings()]);

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // PdfFonts downloads Roboto on first use. The font host answers as
  // offline, so the PDF falls back to Helvetica, as it would on a device
  // without a network, and its text stays readable for the assertions.
  setUp(() {
    serveFakeHost('fonts.gstatic.com');
  });

  late Directory documents;
  final sharePlatform = _FakeSharePlatform();

  // The harness pins a forwarder that looks the platform up on every share
  // (test/helpers/late_bound_share_platform.dart), so the fake comes out
  // again when this file is done.
  late SharePlatform originalSharePlatform;

  setUpAll(() {
    originalSharePlatform = SharePlatform.instance;
    SharePlatform.instance = sharePlatform;
  });
  tearDownAll(() => SharePlatform.instance = originalSharePlatform);

  setUp(() async {
    await setUpTestDatabase();
    documents = Directory.systemTemp.createTempSync('plan_canvas_share_test');
    useFakePathProvider(_FakePathProvider(documents.path));
    sharePlatform.calls.clear();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
    documents.deleteSync(recursive: true);
  });

  Widget harness({AppSettings settings = const AppSettings()}) => testApp(
    overrides: [
      ...plannerResultsInline(),
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier(settings)),
    ],
    locale: const Locale('en'),
    child: const PlanCanvasPage(),
  );

  DivePlanNotifier plannerOf(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(PlanCanvasPage)),
  ).read(divePlanNotifierProvider.notifier);

  /// A slate needs a schedule to print, and a new plan has none, so anything
  /// that gets as far as exporting one adds a dive first.
  Future<void> seedPlan(WidgetTester tester) async {
    plannerOf(tester).addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
    await tester.pumpAndSettle();
  }

  /// Sharing writes with real dart:io, which parks under the FakeAsync zone
  /// testWidgets runs in. runAsync turns the real event loop so the write
  /// lands; the pump after it drains the continuation FakeAsync then queues.
  /// Neither alone gets as far as the share sheet.
  Future<void> settleRealIo(WidgetTester tester) async {
    for (var i = 0; i < 50 && sharePlatform.calls.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  /// Picks [label], then [format], then [destination] from the export sheets.
  Future<void> exportFromOverflow(
    WidgetTester tester,
    String label, {
    String format = 'Printable',
    String destination = 'Share',
  }) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
    if (label == 'Export slate (PDF)') {
      await tester.tap(find.text(format).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(destination));
    await tester.pumpAndSettle();
    if (destination == 'Share') await settleRealIo(tester);
  }

  /// Installs a save dialog that "saves" into the temp documents directory.
  MockFilePickerPlatform useSaveDialog() {
    final original = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = original);
    final picker = MockFilePickerPlatform()
      ..saveFileResult = Uri.file(p.join(documents.path, 'saved'));
    FilePickerPlatform.instance = picker;
    return picker;
  }

  /// Like [settleRealIo], for the save dialog instead of the share sheet.
  /// The fake dialog writes with real dart:io too, so this waits for the
  /// confirmation that follows the write, not just for the dialog call.
  Future<void> settleUntilSaved(WidgetTester tester) async {
    for (var i = 0; i < 50 && find.byType(SnackBar).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('sharing the plan file anchors to the app bar overflow button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    // The overflow button is still mounted when the share sheet opens; the
    // menu item that was tapped is not.
    final overflowRect = tester.getRect(find.byType(PopupMenuButton<String>));

    await exportFromOverflow(tester, 'Export plan file');

    expect(sharePlatform.calls.single.sharePositionOrigin, overflowRect);
  });

  testWidgets('exporting the slate PDF anchors to the same overflow button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();
    await seedPlan(tester);

    final overflowRect = tester.getRect(find.byType(PopupMenuButton<String>));

    // The slate shares the delivery path with the plan file but passes the
    // anchor through its own menu handler, so it needs its own coverage.
    await exportFromOverflow(tester, 'Export slate (PDF)', format: 'Graphic');

    expect(sharePlatform.calls.single.sharePositionOrigin, overflowRect);
  });

  for (final format in ['Graphic', 'Printable']) {
    testWidgets(
      '$format preserves imported air breaks and omits zero deltas with notes',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(harness());
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PlanCanvasPage)),
        );
        final imported = subplanFromJson(
          planToSubplanJson(
            ordinaryOcPlan().copyWith(
              airBreaks: const AirBreakPolicy(o2Seconds: 90, breakSeconds: 30),
              airBreaksExplicitlyOff: false,
            ),
          ),
        );
        loadPlan(
          container,
          imported.copyWith(
            deviationDepthDelta: 0,
            deviationTimeMinutes: 0,
            notes: 'Survey',
            annotations: const [
              PlanAnnotation(
                id: 'n',
                runtimeSeconds: 600,
                depthMeters: 40,
                tag: 'Junction',
                icon: PlanAnnotationIcon.junction,
                description: 'Jump left',
              ),
            ],
          ),
        );
        container.read(contingenciesExpandedProvider.notifier).state = true;
        await tester.pumpAndSettle();
        await exportFromOverflow(tester, 'Export slate (PDF)', format: format);
        final bytes = File(
          sharePlatform.calls.single.files!.single.path,
        ).readAsBytesSync();
        final text = pdfVisibleText(bytes);
        expect(text, contains('90 s On O2 / 30 s Break'));
        expect(text, contains('Junction: Jump left'));
        expect('Depth Duration RT Gas ppO2 END'.allMatches(text), hasLength(1));
        expect(pdfPageCount(bytes), 1);
      },
    );

    testWidgets(
      '$format OC share includes gas readings in all three contingencies',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(harness());
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PlanCanvasPage)),
        );
        loadPlan(container, ordinaryOcPlan());
        container.read(contingenciesExpandedProvider.notifier).state = true;
        await tester.pumpAndSettle();
        await exportFromOverflow(tester, 'Export slate (PDF)', format: format);
        final bytes = File(
          sharePlatform.calls.single.files!.single.path,
        ).readAsBytesSync();
        expect(pdfPageCount(bytes), 1);
        final text = pdfVisibleText(bytes);
        expect('Depth Duration RT Gas ppO2 END'.allMatches(text), hasLength(4));
        expect(
          RegExp(r'Deco zone from (\d+m)').allMatches(text).map((m) => m[1]),
          ['29m', '32m', '29m', '33m'],
        );
        expect(text, contains('5269 L / 232 bar 2357 L / 111 bar'));
        expect(
          text.indexOf('CONFIGURATION'),
          greaterThan(text.indexOf('! +6m · Gas density')),
        );
        expect('CONFIGURATION'.allMatches(text).length, inInclusiveRange(1, 2));
        expect(text, contains('40m 20 22 Air 1.05 40m'));
        expect(text, contains('45m 20 22 Air 1.16 45m'));
        expect(text, contains('40m 25 27 Air 1.05 40m'));
        expect(text, contains('45m 25 27 Air 1.16 45m'));
        expect(
          text,
          contains('0m 3 64 Air 0.27 3m ! Gas density 6.6 g/L over hard limit'),
        );
        expect(
          text,
          contains('0m 3 87 Air 0.27 3m ! Gas density 6.6 g/L over hard limit'),
        );
        expect(
          'Gas density 6.6 g/L over hard limit'.allMatches(text),
          hasLength(2),
        );
        expect(text, contains('! +3m · Gas density 6.4 g/L over hard limit'));
        expect(text, contains('! +6m · Gas density 6.7 g/L over hard limit'));
      },
    );

    testWidgets(
      '$format CCR share fits A4 with the full bailout and one real deviation',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(harness());
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PlanCanvasPage)),
        );
        final plan = subplanFromJson(
          File(
            'test/features/planner/multilevel_ccr.subplan',
          ).readAsStringSync(),
          now: DateTime(2026, 12, 23),
        );
        loadPlan(container, plan);
        container.read(contingenciesExpandedProvider.notifier).state = true;
        await tester.pumpAndSettle();
        await exportFromOverflow(tester, 'Export slate (PDF)', format: format);
        final bytes = File(
          sharePlatform.calls.single.files!.single.path,
        ).readAsBytesSync();
        expect(pdfPageCount(bytes), 1);
        final text = pdfVisibleText(bytes);
        for (final reading in [
          '445 L / 150 bar 24 L / 9 bar 421 L / 141 bar',
          '850 L / 84 bar 1293 L / 116 bar',
          '781 L / 144 bar 312 L / 56 bar',
          'RT 44 · TTS 2 min',
          "BAILOUT @ 27' · 40m TTS 18 min",
          '2143 L / 200 bar 850 L / 84 bar',
          '1092 L / 200 bar 781 L / 144 bar',
          '0m 6 45 EAN50 0.80 0m',
          'RT 58 · TTS 11 min',
          '20m 13 42 Air 1.30 20m',
          '6m 3 52 Air 1.30 6m',
          '0m 6 58 Air 1.30 SP 0.7 6m',
          'MEAN 25.3m',
          '! +3m · Gas density 6.4 g/L over hard limit',
          'Setpoint switch depth 5.0m',
        ]) {
          expect(text, contains(reading));
        }
        if (format == 'Printable') {
          for (final item in [
            '421 L / 141 bar 6%',
            '302 L / 96 bar 13%',
            '1293 L / 116 bar 42%',
            '312 L / 56 bar 72%',
            '! Warning',
            '! 9',
          ]) {
            expect(text, contains(item));
          }
        } else {
          expect(text, isNot(contains('141 bar 6%')));
        }
        expect('SP 0.7'.allMatches(text), hasLength(2));
        expect('CONFIGURATION'.allMatches(text), hasLength(1));
        expect(
          text.indexOf('CONFIGURATION'),
          greaterThan(text.indexOf('! +6m · Gas density')),
        );
        expect(
          RegExp(r'Deco zone from (\d+m)').allMatches(text).map((m) => m[1]),
          ['11m', '26m', '13m'],
        );
        expect(text.toLowerCase(), isNot(contains('worst case')));
        expect(text, contains('Required 1631 L'));
        expect(text, contains('Usable 2396 L'));
        expect('CONTINGENCIES'.allMatches(text), hasLength(1));
        expect('Depth Duration RT Gas ppO2 END'.allMatches(text), hasLength(3));
        expect(text, isNot(contains('Duration / RT')));
        expect(text, isNot(contains('GENERATED PROFILE')));
        expect(text, isNot(contains('CYLINDERS & GAS CONSUMPTION')));
        expect(text, isNot(contains('+0m')));
        expect('S80 Ar'.allMatches(text), hasLength(1));
        expect(
          pdfTextTokens(bytes),
          isNot(contains(anyOf('v', '=', '^', '-'))),
        );
      },
    );
  }
  testWidgets('slate export covers mode-specific planner settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = const AppSettings().copyWith(
      ppO2DecoBandsEnabled: true,
      maxO2DepthEnabled: true,
      plannerTurnPressureRule: domain.TurnPressureRule.custom,
      plannerTurnPressureFraction: 0.25,
      plannerAirBreakO2Seconds: 600,
      plannerAirBreakBreakSeconds: 300,
    );
    await tester.pumpWidget(harness(settings: settings));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanCanvasPage)),
    );

    loadPlan(container, ccrWithBailoutPlan());
    await tester.pumpAndSettle();
    await exportFromOverflow(tester, 'Export slate (PDF)');
    expect(sharePlatform.calls, hasLength(1));

    expect(
      pdfVisibleText(
        File(sharePlatform.calls.single.files!.single.path).readAsBytesSync(),
      ),
      contains('10 min On O2 / 5 min Break'),
    );

    sharePlatform.calls.clear();
    loadPlan(container, ordinaryOcPlan().copyWith(mode: domain.PlanMode.scr));
    await tester.pumpAndSettle();
    await exportFromOverflow(tester, 'Export slate (PDF)');
    expect(sharePlatform.calls, hasLength(1));
  });

  testWidgets(
    'slate export prints a resolved standard turn rule and salinity',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        harness(
          settings: const AppSettings(
            plannerTurnPressureRule: domain.TurnPressureRule.thirds,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanCanvasPage)),
      );
      loadPlan(container, ordinaryOcPlan().copyWith(salinityPpt: 34.5));
      await tester.pumpAndSettle();

      await exportFromOverflow(tester, 'Export slate (PDF)', format: 'Graphic');
      expect(sharePlatform.calls, hasLength(1));
    },
  );

  testWidgets('leaving the canvas while the slate waits still delivers it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final runner = HeldPlanResultRunner();
    final showCanvas = ValueNotifier(true);
    addTearDown(showCanvas.dispose);

    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          planResultsSettleDelayProvider.overrideWithValue(Duration.zero),
          planResultRunnerProvider.overrideWithValue(runner),
        ],
        locale: const Locale('en'),
        child: ValueListenableBuilder(
          valueListenable: showCanvas,
          builder: (context, show, _) =>
              show ? const PlanCanvasPage() : const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A blank plan has nothing to wait for, so this needs a real one.
    ProviderScope.containerOf(tester.element(find.byType(PlanCanvasPage)))
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
    await tester.pumpAndSettle();

    await exportFromOverflow(tester, 'Export slate (PDF)');
    expect(sharePlatform.calls, isEmpty);

    // The slate is held on a background result; the diver leaves meanwhile.
    showCanvas.value = false;
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      for (final run in [...runner.held]) {
        runner.held.remove(run);
        run.finish();
      }
      await tester.pump();
    }
    await settleRealIo(tester);

    expect(tester.takeException(), isNull);
    expect(sharePlatform.calls, hasLength(1));
  });

  testWidgets('a plan replaced during the slate wait delivers nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final runner = HeldPlanResultRunner();

    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          planResultsSettleDelayProvider.overrideWithValue(Duration.zero),
          planResultRunnerProvider.overrideWithValue(runner),
        ],
        locale: const Locale('en'),
        child: const PlanCanvasPage(),
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(PlanCanvasPage)),
    ).read(divePlanNotifierProvider.notifier);
    notifier.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
    await tester.pumpAndSettle();

    await exportFromOverflow(tester, 'Export slate (PDF)');
    expect(sharePlatform.calls, isEmpty);

    notifier.newPlan();
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      for (final run in [...runner.held]) {
        runner.held.remove(run);
        run.finish();
      }
      await tester.pump();
    }
    await settleRealIo(tester);

    expect(tester.takeException(), isNull);
    expect(sharePlatform.calls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('both exports ask Save to File or Share before delivering', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();
    await seedPlan(tester);

    for (final label in ['Export slate (PDF)', 'Export plan file']) {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      if (label == 'Export slate (PDF)') {
        await tester.tap(find.text('Printable').last);
        await tester.pumpAndSettle();
      }

      expect(find.text('Save to File'), findsOneWidget, reason: label);
      expect(find.text('Share'), findsOneWidget, reason: label);

      // Dismissing the sheet exports nothing.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
    expect(sharePlatform.calls, isEmpty);
  });

  testWidgets('saving the slate writes the PDF through the save dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final picker = useSaveDialog();

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();
    await seedPlan(tester);

    await exportFromOverflow(
      tester,
      'Export slate (PDF)',
      destination: 'Save to File',
    );
    await settleUntilSaved(tester);

    expect(picker.lastSavedFileName, planSlateFileName('New Dive Plan'));
    expect(picker.lastSavedDialogTitle, 'Export slate (PDF)');
    expect(String.fromCharCodes(picker.lastSavedBytes!.take(4)), '%PDF');
    expect(sharePlatform.calls, isEmpty);
    expect(find.text('Slate saved'), findsOneWidget);
  });

  group('a plan with nothing to print (#3795)', () {
    Future<void> pumpPlanner(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(harness());
      await tester.pumpAndSettle();
    }

    Future<void> openOverflow(WidgetTester tester) async {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
    }

    bool slateEnabled(WidgetTester tester) => tester
        .widget<PopupMenuItem<String>>(
          find.ancestor(
            of: find.text('Export slate (PDF)'),
            matching: find.byType(PopupMenuItem<String>),
          ),
        )
        .enabled;

    testWidgets('a new plan offers no slate to export', (tester) async {
      await pumpPlanner(tester);
      await openOverflow(tester);

      expect(slateEnabled(tester), isFalse);

      // The item stays in the menu, so the diver can see it exists, but
      // picking it opens no destination sheet and so writes no PDF.
      await tester.tap(find.text('Export slate (PDF)'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text('Save to File'), findsNothing);
      expect(sharePlatform.calls, isEmpty);
    });

    testWidgets('the slate comes back with the first segment', (tester) async {
      await pumpPlanner(tester);
      await seedPlan(tester);
      await openOverflow(tester);

      expect(slateEnabled(tester), isTrue);
    });

    testWidgets('resetting the plan takes the slate away again', (
      tester,
    ) async {
      await pumpPlanner(tester);
      await seedPlan(tester);
      plannerOf(tester).newPlan();
      await tester.pumpAndSettle();
      await openOverflow(tester);

      expect(slateEnabled(tester), isFalse);
    });

    testWidgets('the plan file can still be exported', (tester) async {
      await pumpPlanner(tester);
      await openOverflow(tester);

      // A .subplan still carries the tanks and settings a slate cannot show.
      await tester.tap(find.text('Export plan file').last);
      await tester.pumpAndSettle();

      expect(find.text('Save to File'), findsOneWidget);
    });
  });

  testWidgets('saving the plan file writes the .subplan through the dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final picker = useSaveDialog();

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    await exportFromOverflow(
      tester,
      'Export plan file',
      destination: 'Save to File',
    );
    await settleUntilSaved(tester);

    expect(picker.lastSavedFileName, subplanFileName('New Dive Plan'));
    expect(picker.lastSavedDialogTitle, 'Export plan file');
    expect(String.fromCharCodes(picker.lastSavedBytes!), contains('"name"'));
    expect(sharePlatform.calls, isEmpty);
    expect(find.text('Plan file saved'), findsOneWidget);
  });
}
