import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
  Future<void> openChart(WidgetTester tester, Size size) async {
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
    );
    await tester.tap(find.text(_open));
    await tester.pumpAndSettle();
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
