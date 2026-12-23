import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/dive_day_location.dart';
import 'package:submersion/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_record_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../helpers/mock_providers.dart';
import '../dive_day_test_support.dart';

final _app = DeviceCapabilities.web.copyWith(isBrowser: false);

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required DeviceCapabilities caps,
  bool recording = false,
}) async {
  final recorder = SpyDayRecorder(recording: recording);
  addTearDown(recorder.close);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: home),
      ),
      GoRoute(
        path: kDiveDayLocation,
        builder: (_, _) => const Scaffold(body: Text('dive day page')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await getBaseOverrides(),
        deviceCapabilitiesProvider.overrideWithValue(caps),
        gpsTrackRecorderProvider.overrideWithValue(recorder),
      ].cast(),
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _SheetOpener extends StatelessWidget {
  const _SheetOpener();

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => showAddDiveBottomSheet(
        context: context,
        onLogManually: () {},
        onPlanDive: () {},
      ),
      child: const Text('add'),
    ),
  );
}

/// The two ways into Dive day (#6052).
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('the GPS recording card', () {
    testWidgets('offers Open dive day on a phone, idle and recording', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await _pump(tester, const GpsRecordCard(), caps: _app);
      expect(find.text('Open dive day'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _pump(tester, const GpsRecordCard(), caps: _app, recording: true);
      expect(find.text('Open dive day'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('tapping it opens Dive day', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await _pump(tester, const GpsRecordCard(), caps: _app);

      await tester.tap(find.text('Open dive day'));
      await tester.pumpAndSettle();

      expect(find.text('dive day page'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('does not offer it on a desktop or in a browser', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await _pump(tester, const GpsRecordCard(), caps: _app);
      expect(find.text('Open dive day'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await _pump(tester, const GpsRecordCard(), caps: DeviceCapabilities.web);
      expect(find.text('Open dive day'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('the Add dive sheet', () {
    testWidgets('offers Dive day on a phone, and it opens the page', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await _pump(tester, const _SheetOpener(), caps: _app);
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();

      expect(find.text('Dive day'), findsOneWidget);
      expect(
        find.text(
          'Big buttons for marking dives and logging conditions at the site',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Dive day'));
      await tester.pumpAndSettle();
      expect(find.text('dive day page'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('with every row offered, the last one is still in view on a '
        'short phone', (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await _pump(
        tester,
        const _SheetOpener(),
        caps: _app.copyWith(diveComputerDownload: true, ocrImport: true),
      );
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();

      final last = find.text('Start pre-dive checklist');
      expect(find.text('Scan Paper Log'), findsOneWidget);
      expect(last, findsOneWidget);
      // Wholly on screen: the sheet grows to its rows rather than stopping
      // at the default cap and scrolling the last one off.
      expect(tester.getBottomLeft(last).dy, lessThan(667));
      expect(last.hitTestable(), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('does not offer it on a desktop or in a browser', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await _pump(tester, const _SheetOpener(), caps: _app);
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      expect(find.text('Dive day'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await _pump(tester, const _SheetOpener(), caps: DeviceCapabilities.web);
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      expect(find.text('Dive day'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
