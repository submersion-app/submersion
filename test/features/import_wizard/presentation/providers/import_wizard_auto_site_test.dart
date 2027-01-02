import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/data/services/download_conditions_fetcher.dart';
import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/shared/widgets/wizard/wizard_step_def.dart';

import '../../../../helpers/test_database.dart';

/// Returns [result], first running [during] as if the diver acted mid-import.
class _Adapter implements ImportSourceAdapter {
  _Adapter(this.result);

  final UnifiedImportResult result;
  void Function()? during;

  @override
  void resetState() {}
  @override
  ImportSourceType get sourceType => ImportSourceType.diveComputer;
  @override
  String get displayName => 'Computer A';
  @override
  String get defaultTagName => 'Computer A Import';
  @override
  List<WizardStepDef> get acquisitionSteps => [];
  @override
  Set<DuplicateAction> get supportedDuplicateActions => {DuplicateAction.skip};
  @override
  Set<DuplicateAction> duplicateActionsFor(ImportEntityType type) =>
      supportedDuplicateActions;
  @override
  Future<ImportBundle> buildBundle() => throw UnimplementedError();
  @override
  Future<ImportBundle> checkDuplicates(ImportBundle bundle) =>
      throw UnimplementedError();
  @override
  Future<UnifiedImportResult> performImport(
    ImportBundle bundle,
    Map<ImportEntityType, Set<int>> selections,
    Map<ImportEntityType, Map<int, DuplicateAction>> duplicateActions, {
    bool retainSourceDiveNumbers = false,
    ImportProgressCallback? onProgress,
    ImportCancellationToken? cancelToken,
  }) async {
    during?.call();
    return result;
  }
}

const _bundle = ImportBundle(
  source: ImportSourceInfo(
    type: ImportSourceType.diveComputer,
    displayName: 'Computer A',
  ),
  groups: {},
);

const _imported = UnifiedImportResult(
  importedCounts: {ImportEntityType.dives: 1},
  consolidatedCount: 0,
  skippedCount: 0,
  importedDiveIds: ['d1'],
  fromDeviceDownload: true,
);

/// Issue #5967: a dive computer download links its new dives to the nearest
/// own site once the import is written, and the summary can undo it.
void main() {
  const reef = DiveSite(
    id: 'reef',
    name: 'Reef',
    location: GeoPoint(46.5003, 7.5),
  );

  late Map<String, Dive> dives;
  late int capturesStarted;
  late _Adapter adapter;

  setUp(() {
    dives = {
      'd1': Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1, 13),
        exitLocation: const GeoPoint(46.5, 7.5),
      ),
    };
    capturesStarted = 0;
    adapter = _Adapter(_imported);
  });

  DownloadSiteLinker linker({Future<void> Function()? failUnlink}) =>
      DownloadSiteLinker(
        settings: () => (enabled: true, usePhone: true, radiusMeters: 100),
        settingsFor: (_) async =>
            (enabled: true, usePhone: true, radiusMeters: 100.0),
        settingsLoaded: () async {},
        assignerFor: (radius, fix) => DownloadSiteAssigner(
          loadDive: (id) async => dives[id],
          loadSites: (_) async => [reef],
          setSite: (id, siteId, {required expectedSiteId}) async {
            if (siteId == null) await failUnlink?.call();
            if (dives[id]!.site?.id != expectedSiteId) return false;
            dives[id] = siteId == null
                ? dives[id]!.copyWith(clearSite: true)
                : dives[id]!.copyWith(site: reef);
            return true;
          },
          radiusMeters: radius,
          phoneFix: fix,
        ),
        recordPhonePoints: (_) {},
        phoneAvailable: true,
        captureFactory: () {
          capturesStarted++;
          return DownloadPhoneFixCapture(openStream: () async => null);
        },
        changeLog: <T>(_, _, body) => body(),
        // No change log in a unit test: the linker unlinks on its own.
        undoOperation: (_, _) async {},
      );

  test('does not start the phone capture as the wizard opens', () async {
    // The scan step asks for Bluetooth then, and Android answers one
    // permission request at a time.
    ImportWizardNotifier(adapter, siteLinker: linker());
    await Future<void>.delayed(Duration.zero);
    expect(capturesStarted, 0);
  });

  test('links the new dives and reports them to the summary', () async {
    final wizard = ImportWizardNotifier(adapter, siteLinker: linker())
      ..setBundle(_bundle);

    await wizard.performImport();

    expect(dives['d1']!.site?.id, 'reef');
    expect(wizard.state.autoSites.linked.single.siteName, 'Reef');
    expect(wizard.state.importResult?.importedDiveIds, ['d1']);
  });

  test('undo unlinks them and says so', () async {
    final wizard = ImportWizardNotifier(adapter, siteLinker: linker())
      ..setBundle(_bundle);
    await wizard.performImport();

    await wizard.undoAutoSites();

    expect(dives['d1']!.site, isNull);
    expect(wizard.state.autoSitesUndone, isTrue);
    expect(wizard.state.autoSitesUndoFailed, isFalse);
  });

  test('a failed undo keeps the links and says so', () async {
    final wizard = ImportWizardNotifier(
      adapter,
      siteLinker: linker(failUnlink: () async => throw StateError('locked')),
    )..setBundle(_bundle);
    await wizard.performImport();

    await wizard.undoAutoSites();

    expect(dives['d1']!.site?.id, 'reef');
    expect(wizard.state.autoSitesUndone, isFalse);
    expect(wizard.state.autoSitesUndoFailed, isTrue);
  });

  test('a cancelled import links nothing', () async {
    final wizard = ImportWizardNotifier(adapter, siteLinker: linker())
      ..setBundle(_bundle);
    adapter.during = wizard.cancelImport;

    await wizard.performImport();

    expect(dives['d1']!.site, isNull);
    expect(wizard.state.autoSites.linked, isEmpty);
  });

  test('dives read from files keep the site review', () async {
    final wizard = ImportWizardNotifier(
      _Adapter(
        const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          importedDiveIds: ['d1'],
        ),
      ),
      siteLinker: linker(),
    )..setBundle(_bundle);

    await wizard.performImport();

    expect(dives['d1']!.site, isNull);
    expect(wizard.state.autoSites.linked, isEmpty);
  });

  group('the weather of the new dives (issue #6272)', () {
    late Completer<void> network;
    late List<Set<String>> asked;
    // The site each dive had when its weather was asked for.
    late List<String?> sitesWhenAsked;
    late List<String?> operations;

    setUp(() {
      network = Completer<void>();
      asked = [];
      sitesWhenAsked = [];
      operations = [];
    });

    DownloadConditionsFetcher fetcher() => DownloadConditionsFetcher(
      isEnabledFor: (_) async => true,
      fill: (ids, operationId, _) {
        asked.add(ids);
        operations.add(operationId);
        sitesWhenAsked.addAll([for (final id in ids) dives[id]?.site?.id]);
        return network.future;
      },
    );

    test('is fetched once they have their sites, without holding the '
        'summary', () async {
      final wizard = ImportWizardNotifier(
        adapter,
        siteLinker: linker(),
        conditionsFetcher: fetcher(),
      )..setBundle(_bundle);

      await wizard.performImport();
      await pumpEventQueue();

      expect(wizard.state.importResult?.importedDiveIds, ['d1']);
      expect(wizard.state.isImporting, isFalse);
      expect(asked, [
        {'d1'},
      ]);
      expect(sitesWhenAsked, ['reef']);
      expect(wizard.state.fetchingConditions, isTrue);

      network.complete();
      await pumpEventQueue();
      expect(wizard.state.fetchingConditions, isFalse);
    });

    test('is filed under the import', () async {
      final db = await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      final wizard = ImportWizardNotifier(
        adapter,
        siteLinker: linker(),
        conditionsFetcher: fetcher(),
      )..setBundle(_bundle);

      await wizard.performImport();
      await pumpEventQueue();

      final imports = await (db.select(
        db.changeLogOperations,
      )..where((o) => o.source.equals('import'))).get();
      expect(operations, [imports.single.id]);
    });

    test('goes on when the wizard closes meanwhile', () async {
      final wizard = ImportWizardNotifier(
        adapter,
        siteLinker: linker(),
        conditionsFetcher: fetcher(),
      )..setBundle(_bundle);
      await wizard.performImport();
      await pumpEventQueue();

      wizard.dispose();
      network.complete();
      await pumpEventQueue();

      expect(asked, hasLength(1));
    });

    test('is left alone after a cancelled import', () async {
      final wizard = ImportWizardNotifier(
        adapter,
        siteLinker: linker(),
        conditionsFetcher: fetcher(),
      )..setBundle(_bundle);
      adapter.during = wizard.cancelImport;

      await wizard.performImport();
      await pumpEventQueue();

      expect(asked, isEmpty);
      expect(wizard.state.fetchingConditions, isFalse);
    });

    test('is not fetched for dives read from files', () async {
      final wizard = ImportWizardNotifier(
        _Adapter(
          const UnifiedImportResult(
            importedCounts: {ImportEntityType.dives: 1},
            consolidatedCount: 0,
            skippedCount: 0,
            importedDiveIds: ['d1'],
          ),
        ),
        siteLinker: linker(),
        conditionsFetcher: fetcher(),
      )..setBundle(_bundle);

      await wizard.performImport();
      await pumpEventQueue();

      expect(asked, isEmpty);
      expect(wizard.state.fetchingConditions, isFalse);
    });
  });

  test('an import without a linker reports nothing to undo', () async {
    final wizard = ImportWizardNotifier(adapter)..setBundle(_bundle);

    await wizard.performImport();
    await wizard.undoAutoSites();

    expect(wizard.state.autoSites.isEmpty, isTrue);
    expect(wizard.state.autoSitesUndone, isFalse);
  });
}
