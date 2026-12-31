import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

class _FakeLog extends LogFileService {
  _FakeLog() : super(logDirectory: '');

  @override
  Future<List<String>> readLines() async => [
    '[2026-12-30T09:14:02.118] [APP] [WARN] No reply for Zelda',
  ];
}

/// The wiring every other test replaces with fakes.
void main() {
  ProviderContainer container(Uri? relay) {
    final container = ProviderContainer(
      overrides: [reportRelayUriProvider.overrideWithValue(relay)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the app ships with the address of the live relay', () {
    final shipped = ProviderContainer();
    addTearDown(shipped.dispose);

    expect(
      shipped.read(reportRelayUriProvider),
      Uri.parse('https://report.submersion.app'),
    );
  });

  test('a relay address gives a client and a store', () {
    final live = container(Uri.parse('https://relay.test'));

    expect(live.read(reportRelayClientProvider), isA<ReportRelayClient>());
    expect(live.read(problemReportStoreProvider), isA<ProblemReportStore>());
  });

  test('without a relay address nothing can be sent', () {
    expect(
      () => container(null).read(reportRelayClientProvider),
      throwsA(
        predicate((e) => '$e'.contains('The report relay has no address')),
      ),
    );
  });

  group('the debug log', () {
    ProviderContainer withLog() {
      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(_FakeLog())],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('is masked with the names in the logbook', () async {
      final db = await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('d', 'Zelda', 0, 0)",
      );
      final log = await withLog().read(debugLogSnapshotProvider.future);
      expect(log.text, startsWith('=== Submersion debug log ===\n'));
      expect(log.text, endsWith('No reply for [diver 1]'));
    });

    // The names to mask are in the diver's own logbook, which is closed then.
    test('is not offered while the sample logbook is open', () async {
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      DemoModeGate.instance.debugActive = true;
      addTearDown(applyGlobalTestDefaults);
      await expectLater(
        withLog().read(debugLogSnapshotProvider.future),
        throwsA(isA<DemoModeSealedException>()),
      );
    });

    test('is offered only with a key and the own logbook open', () {
      bool isOffered(List<String> keys, {required bool isDemo}) {
        final container = ProviderContainer(
          overrides: [
            maintainerLogKeysProvider.overrideWithValue(keys),
            demoModeActiveProvider.overrideWithValue(isDemo),
          ],
        );
        addTearDown(container.dispose);
        return container.read(isLogOfferedProvider);
      }

      expect(isOffered(['a key'], isDemo: false), isTrue);
      expect(isOffered(['a key'], isDemo: true), isFalse);
      expect(isOffered([], isDemo: false), isFalse);
    });

    test('is not offered while the logbook cannot be read', () async {
      DatabaseService.instance.resetForTesting();
      final container = withLog();
      await expectLater(
        container.read(debugLogSnapshotProvider.future),
        throwsA(anything),
      );
      expect(container.read(debugLogSnapshotProvider), isA<AsyncError<void>>());
    });
  });
}
