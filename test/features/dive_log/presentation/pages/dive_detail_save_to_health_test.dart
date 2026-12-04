import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_mirror_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../dive_import/fakes/fake_health_export_service.dart';

/// A runner that answers every save with [outcome], and records what it was
/// asked.
class _FixedRunner extends HealthExportRunner {
  _FixedRunner(this.outcome, HealthExportRecordStore records)
    : super(
        service: FakeHealthExportService(),
        records: records,
        loadDive: (_) async => null,
        loadFacts: (_) async => null,
      );

  final HealthExportOutcome outcome;
  final List<({String diveId, bool force})> calls = [];

  @override
  Future<HealthExportOutcome> exportDive(
    String diveId, {
    bool force = false,
    bool prompt = true,
  }) async {
    calls.add((diveId: diveId, force: force));
    return outcome;
  }
}

/// "Save to Apple Health" on the dive page (issue #2931): the page saves the
/// dive, replacing any earlier workout, and says how it went.
void main() {
  Future<_FixedRunner> openAndSave(
    WidgetTester tester,
    HealthExportOutcome outcome,
  ) async {
    final dive = createTestDiveWithBottomTime();
    SharedPreferences.setMockInitialValues({});
    final runner = _FixedRunner(
      outcome,
      HealthExportRecordStore(await SharedPreferences.getInstance()),
    );

    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('overflowed')) return;
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          diveProvider(dive.id).overrideWith((ref) async => dive),
          diveDataSourcesProvider(
            dive.id,
          ).overrideWith((ref) async => <DiveDataSource>[]),
          buddiesForDiveProvider(
            dive.id,
          ).overrideWith((ref) async => <BuddyWithRole>[]),
          siblingDivesProvider(dive.id).overrideWith((ref) async => <Dive>[]),
          mirrorCandidatesProvider(dive.id).overrideWith((ref) async => []),
          healthExportRunnerProvider.overrideWithValue(runner),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiveDetailPage(diveId: dive.id, embedded: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to Apple Health'));
    await tester.pumpAndSettle();
    return runner;
  }

  const messages = {
    HealthExportOutcome.saved: 'Dive saved to Apple Health',
    HealthExportOutcome.upToDate: 'Dive saved to Apple Health',
    HealthExportOutcome.notExportable:
        'Dives that were planned, are drafts, or came from Apple Health are '
        'not saved to it',
    HealthExportOutcome.denied:
        'Allow Submersion to save workouts in Settings > Privacy & Security '
        '> Health',
    HealthExportOutcome.unavailable:
        'Saving dives to Apple Health needs iOS or iPadOS 17 or later',
    HealthExportOutcome.failed: 'Could not save the dive to Apple Health',
  };

  for (final MapEntry(key: outcome, value: message) in messages.entries) {
    testWidgets('says "$message" when the save is ${outcome.name}', (
      tester,
    ) async {
      final runner = await openAndSave(tester, outcome);

      expect(find.text(message), findsOneWidget);
      expect(runner.calls, [
        (diveId: createTestDiveWithBottomTime().id, force: true),
      ]);
    });
  }
}
