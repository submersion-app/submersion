import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/database_repair/database_repair_service.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_job_provider.dart';
import 'package:submersion/features/settings/presentation/pages/repair_database_page.dart';
import 'package:submersion/features/settings/presentation/providers/repair_database_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/folded_duo_window.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// An import that runs on after its wizard closed.
class _RunningImport extends ImportJobNotifier {
  @override
  ImportJobState build() => const ImportJobState(isRunning: true);
}

/// Settings > Data > Data tools > Repair database (issue #6053).
void main() {
  RepairReport report(
    Map<RepairStep, RepairStepState> states, {
    Map<RepairStep, int> corrected = const {},
  }) => RepairReport({
    for (final step in RepairStep.values)
      step: RepairStepResult(
        step,
        state: states[step] ?? RepairStepState.done,
        corrected: corrected[step] ?? 0,
      ),
  });

  late int runs;
  late String? note;
  late Completer<RepairReport> finish;
  late void Function(RepairReport)? progress;

  setUp(() {
    runs = 0;
    note = null;
    progress = null;
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    bool syncing = false,
    bool importing = false,
    bool syncOn = false,
    bool browser = false,
    Size size = const Size(400, 900),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    // Made inside the test, so completing it reaches the test's own clock.
    finish = Completer();
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      initialLocation: '/settings/repair-database',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('settings')),
          routes: [
            GoRoute(
              path: 'repair-database',
              builder: (_, _) => const RepairDatabasePage(),
            ),
            GoRoute(
              path: 'backup',
              builder: (_, _) => const Scaffold(body: Text('backups')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          isSyncingProvider.overrideWithValue(syncing),
          isSyncEnabledProvider.overrideWithValue(syncOn),
          if (importing) importJobProvider.overrideWith(_RunningImport.new),
          if (browser)
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
          databaseRepairRunnerProvider.overrideWithValue(({
            required backupNote,
            onProgress,
          }) {
            runs++;
            note = backupNote;
            progress = onProgress;
            return finish.future;
          }),
        ],
        child: MaterialApp.router(
          locale: locale,
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final button = find.widgetWithText(FilledButton, 'Check and repair');

  Future<void> repair(WidgetTester tester, RepairReport result) async {
    await tester.tap(button);
    await tester.pump();
    finish.complete(result);
    await tester.pumpAndSettle();
  }

  testWidgets('says what it does before it does it', (tester) async {
    await pumpPage(tester);

    expect(
      find.textContaining('Your dives, notes and photos are not deleted.'),
      findsOneWidget,
    );
    expect(find.text('A backup is made first.'), findsOneWidget);
    expect(tester.widget<FilledButton>(button).enabled, isTrue);
    expect(find.text('Dive details'), findsNothing);
    expect(runs, 0);
  });

  testWidgets('waits for a running import, and says so', (tester) async {
    await pumpPage(tester, importing: true);
    expect(tester.widget<FilledButton>(button).enabled, isFalse);
    expect(
      find.text('Available when the current import has finished.'),
      findsOneWidget,
    );
  });

  testWidgets('says that a browser downloads its backup', (tester) async {
    await pumpPage(tester, browser: true);
    expect(find.text('A backup is downloaded first.'), findsOneWidget);
    expect(find.text('A backup is made first.'), findsNothing);
  });

  testWidgets('waits for a running sync and says so', (tester) async {
    await pumpPage(tester, syncing: true);
    expect(tester.widget<FilledButton>(button).enabled, isFalse);
    expect(
      find.text('Available when the current sync has finished.'),
      findsOneWidget,
    );
  });

  testWidgets('shows the running step and cannot be left', (tester) async {
    await pumpPage(tester);
    await tester.tap(button);
    await tester.pump();
    progress!(
      report({
        RepairStep.structure: RepairStepState.running,
        RepairStep.diveDetails: RepairStepState.waiting,
        RepairStep.computers: RepairStepState.waiting,
      }),
    );
    await tester.pump();

    expect(note, 'Before Repair database');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Waiting'), findsNWidgets(2));
    expect(tester.widget<FilledButton>(button).enabled, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(RepairDatabasePage), findsOneWidget);

    finish.complete(report({}));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('settings'), findsOneWidget);
  });

  testWidgets('counts what each step fixed', (tester) async {
    await pumpPage(tester);
    await repair(
      tester,
      report(
        {},
        corrected: {
          RepairStep.structure: 2,
          RepairStep.diveDetails: 15000,
          RepairStep.computers: 1,
        },
      ),
    );

    expect(find.text('Your database has been repaired.'), findsOneWidget);
    expect(find.text('No damage found'), findsOneWidget);
    expect(find.text('2 problems fixed'), findsOneWidget);
    expect(find.text('15,000 problems fixed'), findsOneWidget);
    expect(find.text('1 problem fixed'), findsOneWidget);
  });

  testWidgets('says when there was nothing to fix', (tester) async {
    await pumpPage(tester);
    await repair(tester, report({}));
    expect(find.text('No problems found.'), findsOneWidget);
    expect(find.text('Nothing to fix'), findsNWidgets(3));
  });

  testWidgets('a damaged file leads to the backups', (tester) async {
    await pumpPage(tester);
    await repair(
      tester,
      report({
        for (final step in RepairStep.values) step: RepairStepState.skipped,
        RepairStep.file: RepairStepState.failed,
      }),
    );

    expect(find.textContaining('nothing was changed'), findsOneWidget);
    expect(find.text('Not run'), findsNWidgets(4));
    await tester.tap(find.text('Open backups'));
    await tester.pumpAndSettle();
    expect(find.text('backups'), findsOneWidget);
  });

  testWidgets('a failed backup says nothing was changed', (tester) async {
    await pumpPage(tester);
    await repair(
      tester,
      report({
        RepairStep.backup: RepairStepState.failed,
        RepairStep.structure: RepairStepState.skipped,
        RepairStep.diveDetails: RepairStepState.skipped,
        RepairStep.computers: RepairStepState.skipped,
      }),
    );
    expect(
      find.text('The backup could not be saved, so nothing was changed.'),
      findsOneWidget,
    );
  });

  testWidgets('a step that fails says what it still fixed', (tester) async {
    await pumpPage(tester);
    await repair(
      tester,
      report(
        {RepairStep.diveDetails: RepairStepState.failed},
        corrected: {RepairStep.diveDetails: 3},
      ),
    );
    expect(
      find.text('Some repairs could not be finished. You can try again.'),
      findsOneWidget,
    );
    expect(find.text('Not finished. 3 problems fixed'), findsOneWidget);
  });

  testWidgets('speaks of other devices only when sync is on', (tester) async {
    await pumpPage(tester);
    expect(find.textContaining('other devices'), findsNothing);
    await pumpPage(tester, syncOn: true);
    expect(find.textContaining('other devices'), findsOneWidget);
  });

  for (final width in [320.0, 1400.0]) {
    for (final locale in const [Locale('en'), Locale('de'), Locale('ar')]) {
      testWidgets('fits $width wide at double text size in $locale', (
        tester,
      ) async {
        await pumpPage(
          tester,
          size: Size(width, 700),
          textScale: 2,
          syncOn: true,
          locale: locale,
        );
        final action = find.byType(FilledButton);
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pump();
        finish.complete(
          report(
            {RepairStep.computers: RepairStepState.failed},
            corrected: {
              for (final step in RepairStep.values.skip(2)) step: 15000,
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('keeps clear of the camera beside the page', (tester) async {
    useFoldedDuoLandscape(tester);
    await pumpPage(tester, size: foldedDuoLandscape);
    expectClearOfColumn(tester, button);
  });
}
