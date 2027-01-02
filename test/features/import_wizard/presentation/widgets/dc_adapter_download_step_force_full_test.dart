import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_computer/presentation/providers/discovery_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/download_step_widget.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/dc_adapter_steps.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_import_adapter_deps.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

DiveComputer _computerWithAddress() => DiveComputer.create(
  id: 'dc-1',
  name: 'Test Computer',
  diverId: 'diver-1',
  manufacturer: 'Shearwater',
  model: 'Perdix 2',
).copyWith(bluetoothAddress: 'AA:BB:CC:DD:EE:FF');

Widget _buildDownloadStep({
  Key? key,
  required DiveComputerAdapter adapter,
  required FakeImportAdapterDeps deps,
  required DiveComputer knownComputer,
}) {
  return ProviderScope(
    overrides: [
      diveComputerServiceProvider.overrideWithValue(deps.fakeService),
      diveComputerRepositoryProvider.overrideWithValue(deps.computerRepo),
      // Return an empty descriptor list so DcAdapterDownloadStep synthesizes
      // a DiscoveredDevice from the known computer's bluetoothAddress.
      deviceDescriptorsProvider.overrideWith((ref) async => []),
      // These tests exercise a computer with no stored fingerprint, so
      // DcAdapterDownloadStep waits on this provider before constructing
      // DownloadStepWidget (see the comment at its call site). Override it
      // rather than hitting the real Drift-backed provider, which has no
      // database in this test and would leave the widget on its loading
      // spinner forever.
      firstSyncCutoffDefaultProvider.overrideWith((ref, _) async => null),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: DcAdapterDownloadStep(
          key: key,
          adapter: adapter,
          knownComputer: knownComputer,
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
//
// These tests verify that the adapter's `forceFullDownload` flag is threaded
// through to the DownloadStepWidget's constructor argument. The actual
// reset-then-apply-then-start ordering is verified in
// `test/features/dive_computer/presentation/widgets/download_step_widget_force_full_test.dart`.

final _pastScanTimeout =
    DcAdapterDownloadStep.knownDeviceScanTimeout + const Duration(seconds: 1);

void main() {
  testWidgets(
    'adapter forceFullDownload=true propagates to DownloadStepWidget',
    (tester) async {
      final deps = FakeImportAdapterDeps();
      final computer = _computerWithAddress();
      final adapter = DiveComputerAdapter(
        importService: deps.importService,
        computerRepository: deps.computerRepo,
        diveRepository: deps.diveRepo,
        consolidationService: deps.consolidationService,
        diverId: 'diver-1',
        forceFullDownload: true,
      );

      await tester.pumpWidget(
        _buildDownloadStep(
          adapter: adapter,
          deps: deps,
          knownComputer: computer,
        ),
      );
      // The step first scans for the computer's stored address (issue
      // #1232); the fake service never reports a device, so advance past
      // the scan timeout to reach the synthesized-device fallback.
      await tester.pump();
      await tester.pump(_pastScanTimeout);
      // Only one async gate applies here: deviceDescriptorsProvider
      // (synthesizing a device from the known computer). With
      // forceFullDownload=true, `needsLogDefault` in DcAdapterDownloadStep
      // is false, so firstSyncCutoffDefaultProvider is never watched and
      // has no gate to settle. The extra pump is harmless -- it just covers
      // a frame with nothing left to resolve.
      await tester.pump();
      await tester.pump();

      final step = tester.widget<DownloadStepWidget>(
        find.byType(DownloadStepWidget),
      );
      expect(step.forceFullDownload, isTrue);
    },
  );

  // Issue #6420: a newest-first computer sends a dive or two from before the
  // date.
  group('a re-import from a date', () {
    DownloadedDive diveAt(DateTime start) => DownloadedDive(
      startTime: start,
      durationSeconds: 3000,
      maxDepth: 20,
      profile: const [],
    );

    /// Opens the step and returns its container, on the date prompt.
    Future<ProviderContainer> open(
      WidgetTester tester,
      DiveComputerAdapter adapter,
      FakeImportAdapterDeps deps,
    ) async {
      await tester.pumpWidget(
        _buildDownloadStep(
          adapter: adapter,
          deps: deps,
          knownComputer: _computerWithAddress(),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DcAdapterDownloadStep)),
      );
      await tester.pump();
      await tester.pump(_pastScanTimeout);
      await tester.pump();
      await tester.pump();
      return container;
    }

    DiveComputerAdapter reimport(FakeImportAdapterDeps deps) =>
        DiveComputerAdapter(
          importService: deps.importService,
          computerRepository: deps.computerRepo,
          diveRepository: deps.diveRepo,
          consolidationService: deps.consolidationService,
          diverId: 'diver-1',
          forceFullDownload: true,
        );

    DownloadState finished(List<DownloadedDive> dives) => DownloadState(
      phase: DownloadPhase.complete,
      newDivesOnly: false,
      sinceCutoff: DateTime.utc(2026, 9, 30, 23, 59, 59),
      downloadedDives: dives,
    );

    // Finding only those is an empty re-import, and not proof that the log
    // holds them.
    testWidgets('is empty when every dive is older', (tester) async {
      final deps = FakeImportAdapterDeps();
      final container = await open(tester, reimport(deps), deps);
      container.read(downloadNotifierProvider.notifier).state = finished([
        diveAt(DateTime.utc(2026, 9, 28, 10)),
      ]);
      await tester.pump();
      await tester.pump();

      expect(find.byType(DcNoNewDivesView), findsOneWidget);
      // Names the date the diver picked, not the cutoff just before it.
      expect(find.textContaining(RegExp(r'No dives from .*Oct')), findsOne);
    });

    testWidgets('keeps the dives on and after it', (tester) async {
      final deps = FakeImportAdapterDeps();
      final adapter = reimport(deps);
      final container = await open(tester, adapter, deps);
      final later = DateTime.utc(2026, 10, 3, 9);
      final midnight = DateTime.utc(2026, 10, 1);
      container.read(downloadNotifierProvider.notifier).state = finished([
        diveAt(later),
        diveAt(midnight),
        diveAt(DateTime.utc(2026, 9, 28, 10)),
      ]);
      await tester.pump();
      await tester.pump();

      expect(find.byType(DcNoNewDivesView), findsNothing);
      final bundle = await tester.runAsync(adapter.buildBundle);
      final dives = bundle!.groups[ImportEntityType.dives]!;
      expect(dives.items, hasLength(2));
      expect(dives.autoSkipIndices ?? const <int>{}, isEmpty);
    });

    // Back from Review shows the prompt again. Next must not lead to the
    // dives of the earlier download once another date can be picked.
    testWidgets('blocks Next again when the prompt comes back', (tester) async {
      final deps = FakeImportAdapterDeps();
      final adapter = reimport(deps);
      final container = await open(tester, adapter, deps);
      container.read(dcAdapterDownloadCanAdvanceProvider.notifier).state = true;

      await tester.pumpWidget(
        _buildDownloadStep(
          key: const Key('reopened'),
          adapter: adapter,
          deps: deps,
          knownComputer: _computerWithAddress(),
        ),
      );
      await tester.pump();

      expect(container.read(dcAdapterDownloadCanAdvanceProvider), isFalse);
      await tester.pump(_pastScanTimeout);
    });
  });

  testWidgets(
    'adapter forceFullDownload=false (default) propagates to DownloadStepWidget',
    (tester) async {
      final deps = FakeImportAdapterDeps();
      final computer = _computerWithAddress();
      final adapter = DiveComputerAdapter(
        importService: deps.importService,
        computerRepository: deps.computerRepo,
        diveRepository: deps.diveRepo,
        consolidationService: deps.consolidationService,
        diverId: 'diver-1',
      );

      await tester.pumpWidget(
        _buildDownloadStep(
          adapter: adapter,
          deps: deps,
          knownComputer: computer,
        ),
      );
      // Advance past the saved-address scan (see the first test).
      await tester.pump();
      await tester.pump(_pastScanTimeout);
      // Two async gates settle in sequence before DownloadStepWidget is
      // constructed: deviceDescriptorsProvider (synthesizing a device from
      // the known computer), then firstSyncCutoffDefaultProvider (only
      // watched when this computer has no stored fingerprint). Each
      // resolution triggers a rebuild on its own frame.
      await tester.pump();
      await tester.pump();

      final step = tester.widget<DownloadStepWidget>(
        find.byType(DownloadStepWidget),
      );
      expect(step.forceFullDownload, isFalse);
    },
  );
}
