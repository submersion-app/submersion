// Issue #3482: the data tools moved off the Data page onto their own Data
// tools page under Advanced, each still opening its own page. #3422 added
// the table editor, #4465 the relink of data sources, which runs in place,
// #4590 the raw dive computer data page.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/settings/presentation/pages/data_tools_page.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/data_row_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_log_file_service.dart';

void main() {
  Future<GoRouter> pumpPage(
    WidgetTester tester, {
    bool debugMode = false,
    bool demoActive = false,
    bool browser = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({'debug_mode_enabled': debugMode});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      initialLocation: '/settings/data-tools',
      routes: [
        GoRoute(
          path: '/settings/data-tools',
          builder: (context, state) => const DataToolsPage(),
        ),
        for (final path in const [
          '/settings/fix-dive-times',
          '/settings/link-buddy-names',
          '/settings/retype-other-gear',
          '/settings/data-quality',
          '/settings/table-editor',
          '/settings/reparse-dives',
          '/settings/raw-dive-data',
          '/settings/repair-database',
          '/settings/agent-access',
        ])
          GoRoute(
            path: path,
            builder: (context, state) => Scaffold(body: Text('page $path')),
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          logFileServiceProvider.overrideWithValue(testLogFileService()),
          demoModeActiveProvider.overrideWithValue(demoActive),
          if (browser)
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('lists the nine tools and pushes their routes', (tester) async {
    await pumpPage(tester);

    expect(find.text('Data tools'), findsOneWidget);
    // Same row widget as the Data page, so the tools look like its rows.
    expect(find.byType(DataRowTile), findsNWidgets(9));
    for (final title in const [
      'Fix dive times',
      'Link buddy names',
      'Retype gear marked Other',
      'Data quality',
      'Table editor',
      'Re-parse dives',
      'Raw dive computer data',
      'Relink data sources',
      'Repair database',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }

    await tester.tap(find.text('Fix dive times'));
    await tester.pumpAndSettle();
    expect(find.text('page /settings/fix-dive-times'), findsOneWidget);
  });

  testWidgets('each tool opens its own page', (tester) async {
    for (final (title, path) in const [
      ('Link buddy names', '/settings/link-buddy-names'),
      ('Retype gear marked Other', '/settings/retype-other-gear'),
      ('Data quality', '/settings/data-quality'),
      ('Table editor', '/settings/table-editor'),
      ('Re-parse dives', '/settings/reparse-dives'),
      ('Raw dive computer data', '/settings/raw-dive-data'),
      ('Repair database', '/settings/repair-database'),
    ]) {
      await pumpPage(tester);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('page $path'), findsOneWidget, reason: title);
    }
  });

  testWidgets('hides the agent access row off the desktop', (tester) async {
    await pumpPage(tester);
    expect(find.byType(DataRowTile), findsNWidgets(9));
    expect(find.text('Agent access'), findsNothing);
  });

  testWidgets('shows the agent access row on desktop, debug mode off', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpPage(tester);
    expect(find.byType(DataRowTile), findsNWidgets(10));
    expect(find.text('Agent access'), findsOneWidget);
    await tester.tap(find.text('Agent access'));
    await tester.pumpAndSettle();
    expect(find.text('page /settings/agent-access'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('keeps the agent access row off phones even in debug mode', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpPage(tester, debugMode: true);
    expect(find.byType(DataRowTile), findsNWidgets(9));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('disables the agent access row in demo mode', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpPage(tester, debugMode: true, demoActive: true);
    final row = tester.widget<DataRowTile>(
      find.widgetWithText(DataRowTile, 'Agent access'),
    );
    expect(row.enabled, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('disables the database repair in demo mode', (tester) async {
    await pumpPage(tester, demoActive: true);
    final row = tester.widget<DataRowTile>(
      find.widgetWithText(DataRowTile, 'Repair database'),
    );
    expect(row.enabled, isFalse);
  });

  testWidgets('keeps the agent access row off a browser even in debug mode', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpPage(tester, debugMode: true, browser: true);
    // The eight tools a browser can run: no re-parse (the dive parser is
    // native) and no agent access row.
    expect(find.byType(DataRowTile), findsNWidgets(8));
    expect(find.text('Agent access'), findsNothing);
    expect(find.text('Re-parse dives'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a browser still offers the raw dive computer data page, '
      'since synced raw data can be discarded there', (tester) async {
    await pumpPage(tester, browser: true);
    await tester.tap(find.text('Raw dive computer data'));
    await tester.pumpAndSettle();
    expect(find.text('page /settings/raw-dive-data'), findsOneWidget);
  });
}
