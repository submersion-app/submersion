import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/data/services/health_export_scheduler.dart';
import 'package:submersion/features/dive_import/data/services/health_export_sweep.dart';
import 'package:submersion/features/dive_import/domain/services/health_import_service.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/dive_import/presentation/health_auto_export.dart';
import 'package:submersion/features/dive_import/presentation/providers/dive_import_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_scheduler_provider.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/pages/settings_page.dart';
import 'package:submersion/features/settings/presentation/widgets/apple_health_settings_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../dive_import/fakes/fake_health_export_service.dart';

class _Health extends Fake implements HealthImportService {
  _Health({this.completes = true, this.failBodyRead = false});

  final bool completes;
  final bool failBodyRead;
  final asked = <String>[];

  @override
  Future<bool> requestPermissions() async {
    asked.add('dives');
    return completes;
  }

  @override
  Future<bool> requestMetricsPermissions() async {
    asked.add('metrics');
    return completes;
  }

  @override
  Future<bool> requestBodyCompositionPermissions() async {
    asked.add('bodyComposition');
    return completes;
  }

  @override
  Future<HealthPermissionStatus> permissionStatus() async =>
      HealthPermissionStatus.granted;

  @override
  Future<List<HealthBodyMeasurement>> fetchBodyMeasurements({
    required DateTime start,
    required DateTime end,
  }) async {
    if (failBodyRead) throw StateError('Health read failed');
    return const [];
  }
}

/// The Apple Health switches (issue #637): iOS only, each asks Health for
/// what it reads, and names the diver it belongs to.
void main() {
  Future<_Health> pump(
    WidgetTester tester, {
    bool dataSources = false,
    bool completes = true,
    bool failBodyRead = false,
    FakeHealthExportService? export,
    List<String> earlierDives = const [],
    bool recordedByAppleWatch = true,
    Future<void>? holdSaves,
    HealthExportScheduler? scheduler,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final records = HealthExportRecordStore(prefs);
    // Unless [recordedByAppleWatch] is false, an Apple Watch also recorded
    // every dive the backfill finds, so Health holds it already: each counts
    // as skipped. The dives are from a month ago, before saving starts.
    final now = DateTime.now();
    final earlier = DateTime.utc(now.year, now.month, now.day - 30);
    final sweep = export == null
        ? null
        : HealthExportSweep(
            service: export,
            runner: HealthExportRunner(
              service: export,
              records: records,
              loadDive: (id) async {
                await holdSaves;
                return Dive(
                  id: id,
                  dateTime: earlier,
                  runtime: const Duration(minutes: 40),
                );
              },
              loadFacts: (_) async => DiveExportFacts(
                syncVersion: 1,
                diverId: 'a',
                recordedByAppleWatch: recordedByAppleWatch,
              ),
            ),
            records: records,
            loadCandidates: (_, since) async => [
              if (!since.isAfter(earlier))
                for (final id in earlierDives) (id: id, syncVersion: 1),
            ],
            loadSavedFacts: (ids) async => {
              for (final id in ids)
                id: DiveExportFacts(
                  syncVersion: 1,
                  diverId: 'a',
                  recordedByAppleWatch: recordedByAppleWatch,
                ),
            },
          );
    final health = _Health(completes: completes, failBodyRead: failBodyRead);
    final diver = Diver(
      id: 'a',
      name: 'Alex',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          healthImportServiceProvider.overrideWithValue(health),
          healthExportServiceProvider.overrideWithValue(export),
          healthExportSweepProvider.overrideWithValue(sweep),
          if (scheduler != null)
            healthExportSchedulerProvider.overrideWithValue(scheduler),
          healthSettingsProvider.overrideWith(
            (ref) =>
                HealthSettingsNotifier(prefs, diverExists: (_) async => true),
          ),
          allDiversProvider.overrideWith((ref) async => [diver]),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: dataSources
              ? const SettingsSectionDetailPage(sectionId: 'dataSources')
              : const Scaffold(body: AppleHealthSettingsSection()),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    await container.read(currentDiverIdProvider.notifier).setCurrentDiver('a');
    await tester.pumpAndSettle();
    return health;
  }

  testWidgets('Data Sources discloses the active energy workout data type', (
    tester,
  ) async {
    await pump(tester, dataSources: true);
    expect(
      find.text('Active Energy - energy recorded with your dive workouts'),
      findsOneWidget,
    );
  });

  testWidgets('shows nothing off iOS', (tester) async {
    await pump(tester);

    expect(find.byType(SwitchListTile), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('turning on automatic import asks Health and binds the diver', (
    tester,
  ) async {
    final health = await pump(tester);

    await tester.tap(find.text('Import Apple Watch dives automatically'));
    await tester.pumpAndSettle();

    expect(health.asked, ['dives']);
    expect(find.text('For: Alex'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('turning on heart rate asks Health for heart rate and sleep', (
    tester,
  ) async {
    final health = await pump(tester);

    await tester.tap(find.text('Heart rate, recovery and sleep'));
    await tester.pumpAndSettle();

    expect(health.asked, ['metrics']);
    expect(find.text('For: Alex'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('turning on body composition imports the history', (
    tester,
  ) async {
    final health = await pump(tester);

    await tester.tap(find.text('Body composition from Apple Health'));
    await tester.pumpAndSettle();

    expect(health.asked, ['bodyComposition']);
    expect(find.text('For: Alex'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('body history failure does not undo the enabled switch', (
    tester,
  ) async {
    final health = await pump(tester, failBodyRead: true);

    await tester.tap(find.text('Body composition from Apple Health'));
    await tester.pumpAndSettle();

    expect(health.asked, ['bodyComposition']);
    expect(find.text('For: Alex'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('turning body composition off unbinds the diver', (tester) async {
    final health = await pump(tester);

    await tester.tap(find.text('Body composition from Apple Health'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Body composition from Apple Health'));
    await tester.pumpAndSettle();

    expect(health.asked, ['bodyComposition']);
    expect(find.text('For: Alex'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a request that fails leaves the switch off', (tester) async {
    await pump(tester, completes: false);

    await tester.tap(find.text('Import Apple Watch dives automatically'));
    await tester.pumpAndSettle();

    expect(find.text('For: Alex'), findsNothing);
    final tile = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile).first,
    );
    expect(tile.value, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('saving to Apple Health is offered only where Health is', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Save dives to Apple Health'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('turning on saving asks Health, binds the diver from today', (
    tester,
  ) async {
    final export = FakeHealthExportService();
    await pump(tester, export: export);

    await tester.tap(find.text('Save dives to Apple Health'));
    await tester.pumpAndSettle();

    expect(export.authorizationRequests, 1);
    expect(find.text('For: Alex'), findsOneWidget);
    expect(find.textContaining('Dives from'), findsOneWidget);
    expect(find.text('Also save earlier dives'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a refused permission leaves saving off and says why', (
    tester,
  ) async {
    final export = FakeHealthExportService()..authorized = false;
    await pump(tester, export: export);

    await tester.tap(find.text('Save dives to Apple Health'));
    await tester.pumpAndSettle();

    expect(find.text('Also save earlier dives'), findsNothing);
    expect(find.textContaining('Privacy & Security'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  Future<void> turnOnSaving(WidgetTester tester) async {
    await tester.tap(find.text('Save dives to Apple Health'));
    await tester.pumpAndSettle();
  }

  testWidgets('says that estimated active energy is saved', (tester) async {
    await pump(tester, export: FakeHealthExportService());

    expect(find.textContaining('No energy burned'), findsNothing);
    expect(find.textContaining('estimated active energy'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('offers active energy only while saving lacks it, and saves the '
      'dives waiting for it', (tester) async {
    final export = FakeHealthExportService()..energyAuthorized = false;
    var sweeps = 0;
    final scheduler = HealthExportScheduler(run: () async => sweeps++);
    addTearDown(scheduler.dispose);
    await pump(tester, export: export, scheduler: scheduler);
    expect(find.text('Allow active energy'), findsNothing);
    await turnOnSaving(tester);
    expect(find.text('Allow active energy'), findsOneWidget);
    final before = sweeps;

    export.energyAnswer = true;
    await tester.tap(find.text('Allow active energy'));
    await tester.pumpAndSettle();

    expect(find.text('Allow active energy'), findsNothing);
    expect(sweeps, before + 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('says where to allow active energy once it was refused', (
    tester,
  ) async {
    final export = FakeHealthExportService()..energyAuthorized = false;
    await pump(tester, export: export);
    await turnOnSaving(tester);

    await tester.tap(find.text('Allow active energy'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('save active energy in Settings'),
      findsOneWidget,
    );
    expect(find.text('Allow active energy'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('active energy allowed in the Settings app is seen on the way '
      'back', (tester) async {
    final export = FakeHealthExportService()..energyAuthorized = false;
    await pump(tester, export: export);
    await turnOnSaving(tester);
    expect(find.text('Allow active energy'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    export.energyAuthorized = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Allow active energy'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('turning saving off unbinds the diver', (tester) async {
    await pump(tester, export: FakeHealthExportService());
    await turnOnSaving(tester);

    await tester.tap(find.text('Save dives to Apple Health'));
    await tester.pumpAndSettle();

    expect(find.text('For: Alex'), findsNothing);
    expect(find.text('Also save earlier dives'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('saving stays off where Health cannot hold dives', (
    tester,
  ) async {
    final export = FakeHealthExportService()..available = false;
    await pump(tester, export: export);

    await turnOnSaving(tester);

    expect(export.authorizationRequests, 0);
    expect(find.text('Also save earlier dives'), findsNothing);
    expect(find.textContaining('iOS or iPadOS 17'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'saving earlier dives moves the start back and says how it went',
    (tester) async {
      final export = FakeHealthExportService();
      await pump(tester, export: export, earlierDives: ['d1', 'd2']);
      await turnOnSaving(tester);
      final today = DateTime.now();

      await tester.tap(find.text('Also save earlier dives'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Saved: 0. Skipped: 2.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.textContaining(RegExp('Dives from .*\\b${today.year - 1}\\b')),
        findsOneWidget,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('saving earlier dives without permission says why', (
    tester,
  ) async {
    final export = FakeHealthExportService();
    await pump(tester, export: export, earlierDives: ['d1']);
    await turnOnSaving(tester);
    export.authorized = false;

    await tester.tap(find.text('Also save earlier dives'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Privacy & Security'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('cancelling the date keeps the start date', (tester) async {
    await pump(tester, export: FakeHealthExportService());
    await turnOnSaving(tester);
    final before = tester.widget<Text>(find.textContaining('Dives from')).data;

    await tester.tap(find.text('Also save earlier dives'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(tester.widget<Text>(find.textContaining('Dives from')).data, before);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold)));

  ListTile backfillTile(WidgetTester tester) => tester.widget<ListTile>(
    find.ancestor(
      of: find.text('Also save earlier dives'),
      matching: find.byType(ListTile),
    ),
  );

  testWidgets('saving earlier dives waits for a save already going', (
    tester,
  ) async {
    final export = FakeHealthExportService();
    final gate = Completer<void>();
    var scheduled = 0;
    final scheduler = HealthExportScheduler(
      run: () async {
        scheduled++;
        await gate.future;
      },
    );
    addTearDown(scheduler.dispose);
    await pump(
      tester,
      export: export,
      earlierDives: ['d1'],
      recordedByAppleWatch: false,
      scheduler: scheduler,
    );
    await turnOnSaving(tester);
    expect(scheduled, 1);

    await tester.tap(find.text('Also save earlier dives'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump();
    expect(export.saveCalls, isEmpty);

    gate.complete();
    await tester.pumpAndSettle();
    expect(export.saveCalls, ['d1']);
    expect(scheduled, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'saving earlier dives closes its own progress, not a dialog over it',
    (tester) async {
      final export = FakeHealthExportService();
      final hold = Completer<void>();
      await pump(
        tester,
        export: export,
        earlierDives: ['d1'],
        recordedByAppleWatch: false,
        holdSaves: hold.future,
      );
      await turnOnSaving(tester);

      await tester.tap(find.text('Also save earlier dives'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(LinearProgressIndicator)),
          builder: (_) => const AlertDialog(content: Text('Keep this draft?')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      hold.complete();
      await tester.pumpAndSettle();

      expect(find.text('Keep this draft?'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('saving earlier dives counts the dives Health refused', (
    tester,
  ) async {
    final export = FakeHealthExportService()..failures['d1'] = 'refused';
    await pump(
      tester,
      export: export,
      earlierDives: ['d1'],
      recordedByAppleWatch: false,
    );
    await turnOnSaving(tester);

    await tester.tap(find.text('Also save earlier dives'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Saved: 0. Skipped: 0. Failed: 1.'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'reaching back to 1950 opens the picker there, then offers no more',
    (tester) async {
      await pump(tester, export: FakeHealthExportService());
      await turnOnSaving(tester);
      await containerOf(tester)
          .read(healthSettingsProvider.notifier)
          .setExportSince(DateTime.utc(1950, 6));
      await tester.pumpAndSettle();
      expect(backfillTile(tester).enabled, isTrue);

      await tester.tap(find.text('Also save earlier dives'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.textContaining('1950'), findsOneWidget);
      expect(backfillTile(tester).enabled, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
