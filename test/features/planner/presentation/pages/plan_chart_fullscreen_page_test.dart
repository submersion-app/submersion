import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/pages/plan_chart_fullscreen_page.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/shell_chrome_scope.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/planner_results.dart';
import '../../../../helpers/test_app.dart';

const _open = 'Open chart';

void main() {
  late ShellChromeController chrome;
  late List<MethodCall> platformCalls;

  setUp(() {
    chrome = ShellChromeController();
    platformCalls = [];
  });

  tearDown(() => chrome.dispose());

  /// Mounts a launcher page under a shell chrome scope, the way the planner
  /// canvas sits inside MainScaffold, and opens the full-screen chart from it.
  /// With [settle] false it stops on the push's first frame, while the
  /// transition is still under way.
  Future<void> openChart(
    WidgetTester tester,
    Size size, {
    TextDirection textDirection = TextDirection.ltr,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        platformCalls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          planResultsSettleDelayProvider.overrideWithValue(Duration.zero),
          planResultRunnerProvider.overrideWithValue(HeldPlanResultRunner()),
        ],
        child: ShellChromeScope(
          controller: chrome,
          child: Directionality(
            textDirection: textDirection,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PlanChartFullscreenPage(),
                    ),
                  ),
                  child: const Text(_open),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(_open));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  String? lastUiMode() =>
      platformCalls
              .lastWhere(
                (c) => c.method == 'SystemChrome.setEnabledSystemUIMode',
                orElse: () => const MethodCall('none'),
              )
              .arguments
          as String?;

  group('in landscape', () {
    const landscape = Size(800, 360);

    testWidgets('hides the shell chrome while open, and gives it back', (
      tester,
    ) async {
      await openChart(tester, landscape);
      expect(chrome.isHidden, isTrue);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.byType(PlanChartFullscreenPage), findsNothing);
      expect(chrome.isHidden, isFalse);
    });

    testWidgets('hides the shell chrome only once the push has landed', (
      tester,
    ) async {
      // Hidden from the push's first frame, the shell would lay the canvas
      // out at the chromeless size while it still shows under the incoming
      // chart: its bottom bar gone mid-transition and, on a landscape phone
      // with a rail, the canvas flipped into its wide layout.
      await openChart(tester, landscape, settle: false);
      expect(find.byType(PlanChartFullscreenPage), findsOneWidget);
      expect(chrome.isHidden, isFalse);

      await tester.pumpAndSettle();
      expect(chrome.isHidden, isTrue);
    });

    testWidgets('gives the shell chrome back as soon as Back starts', (
      tester,
    ) async {
      await openChart(tester, landscape);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // The chart is still on its way out; the canvas it uncovers already
      // has its navigation back.
      expect(find.byType(PlanChartFullscreenPage), findsOneWidget);
      expect(chrome.isHidden, isFalse);
    });

    testWidgets('shows the system bars again before going edge to edge', (
      tester,
    ) async {
      // edgeToEdge alone does nothing below Android 10, which would leave
      // Android 8 and 9 without status and navigation bars after the chart.
      await openChart(tester, landscape);
      final opened = platformCalls.length;

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      final closing = [
        for (final call in platformCalls.skip(opened))
          if (call.method.startsWith('SystemChrome.setEnabledSystemUI'))
            '${call.method} ${call.arguments}',
      ];
      expect(closing, [
        'SystemChrome.setEnabledSystemUIOverlays '
            '[SystemUiOverlay.top, SystemUiOverlay.bottom]',
        'SystemChrome.setEnabledSystemUIMode SystemUiMode.edgeToEdge',
      ]);
    });

    testWidgets('gives the shell chrome back while a page covers the chart', (
      tester,
    ) async {
      // A page pushed above the planner on the shell navigator, such as the
      // import wizard a shared file opens, leaves the chart's own route
      // settled; it must still get the shell's navigation and insets.
      await openChart(tester, landscape);
      expect(chrome.isHidden, isTrue);

      final navigator = Navigator.of(
        tester.element(find.byType(PlanChartFullscreenPage)),
        rootNavigator: true,
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covering page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(chrome.isHidden, isFalse);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byType(PlanChartFullscreenPage), findsOneWidget);
      expect(chrome.isHidden, isTrue);
    });

    testWidgets('gives the system bars back while a page covers the chart', (
      tester,
    ) async {
      // The covering page, such as the import wizard, is a page of its own:
      // it must not run without a status or navigation bar because the
      // chart beneath it went immersive.
      await openChart(tester, landscape);
      final opened = platformCalls.length;

      final navigator = Navigator.of(
        tester.element(find.byType(PlanChartFullscreenPage)),
        rootNavigator: true,
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covering page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final covered = [
        for (final call in platformCalls.skip(opened))
          if (call.method.startsWith('SystemChrome.setEnabledSystemUI'))
            '${call.method} ${call.arguments}',
      ];
      expect(covered, [
        'SystemChrome.setEnabledSystemUIOverlays '
            '[SystemUiOverlay.top, SystemUiOverlay.bottom]',
        'SystemChrome.setEnabledSystemUIMode SystemUiMode.edgeToEdge',
      ]);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(lastUiMode(), 'SystemUiMode.immersiveSticky');
    });

    testWidgets('keeps the bars hidden for a chart opened over another', (
      tester,
    ) async {
      // A quick double tap on the expand button pushes the chart twice. The
      // covered one must not hand the bars back while the other still shows.
      await openChart(tester, landscape);
      final first = tester.element(find.byType(PlanChartFullscreenPage));
      unawaited(
        Navigator.of(first).push(
          MaterialPageRoute<void>(
            builder: (_) => const PlanChartFullscreenPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(lastUiMode(), 'SystemUiMode.immersiveSticky');

      Navigator.of(first).pop();
      await tester.pumpAndSettle();
      expect(find.byType(PlanChartFullscreenPage), findsOneWidget);
      expect(lastUiMode(), 'SystemUiMode.immersiveSticky');
    });

    testWidgets('hides the system bars while open, and gives them back', (
      tester,
    ) async {
      await openChart(tester, landscape);
      expect(lastUiMode(), 'SystemUiMode.immersiveSticky');

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(lastUiMode(), 'SystemUiMode.edgeToEdge');
    });

    testWidgets('drops the app bar and gives the chart the full height', (
      tester,
    ) async {
      await openChart(tester, landscape);

      expect(find.byType(AppBar), findsNothing);
      final chart = tester.getRect(find.byType(PlanProfileChart));
      expect(chart.height, greaterThan(landscape.height * 0.9));
      // The back button sits beside the chart, never over its axis.
      final back = tester.getRect(find.byTooltip('Back'));
      expect(back.right, lessThanOrEqualTo(chart.left));
    });

    testWidgets('keeps the chart and the back button clear of a cut-out', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(left: 40);
      addTearDown(tester.view.resetPadding);
      await openChart(tester, landscape);

      expect(
        tester.getRect(find.byTooltip('Back')).left,
        greaterThanOrEqualTo(40),
      );
    });

    testWidgets('right to left, insets the back button from the screen edge', (
      tester,
    ) async {
      await openChart(tester, landscape, textDirection: TextDirection.rtl);

      final back = tester.getRect(
        find.ancestor(
          of: find.byType(BackButtonIcon),
          matching: find.byType(IconButton),
        ),
      );
      final chart = tester.getRect(find.byType(PlanProfileChart));
      expect(back.right, landscape.width - Spacing.s4);
      expect(back.left, greaterThanOrEqualTo(chart.right));
    });
  });

  group('in portrait', () {
    const portrait = Size(400, 800);

    testWidgets('keeps the app bar and still hides the shell chrome', (
      tester,
    ) async {
      await openChart(tester, portrait);

      expect(find.byType(AppBar), findsOneWidget);
      expect(chrome.isHidden, isTrue);
      expect(lastUiMode(), 'SystemUiMode.immersiveSticky');
    });
  });

  testWidgets('turning the phone keeps the chart and its state', (
    tester,
  ) async {
    await openChart(tester, const Size(400, 800));
    final before = tester.state(find.byType(PlanProfileChart));

    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(tester.state(find.byType(PlanProfileChart)), same(before));

    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(tester.state(find.byType(PlanProfileChart)), same(before));
  });

  testWidgets('outside a shell the page opens without a chrome scope', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          planResultsSettleDelayProvider.overrideWithValue(Duration.zero),
          planResultRunnerProvider.overrideWithValue(HeldPlanResultRunner()),
        ],
        child: const PlanChartFullscreenPage(),
      ),
    );
    await tester.pump();

    expect(find.byType(PlanProfileChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
