// Issue #5967: the page a file import and a connected Garmin share links the
// dives read from the watch to the nearest own site, and leaves those of a
// file for the site review. The weather of those from the watch is then
// fetched (issue #6272).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/import_wizard/data/adapters/universal_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/presentation/pages/unified_import_wizard.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

const _bundle = ImportBundle(
  source: ImportSourceInfo(
    type: ImportSourceType.universal,
    displayName: 'File Import',
  ),
  groups: {},
);

/// Has written dive d1 already, and says so once [written] completes.
class _WrittenAdapter extends UniversalAdapter {
  _WrittenAdapter({
    required super.ref,
    required this.fromWatch,
    required this.written,
  });

  final bool fromWatch;
  final Future<void> written;

  @override
  Future<UnifiedImportResult> performImport(
    ImportBundle bundle,
    Map<ImportEntityType, Set<int>> selections,
    Map<ImportEntityType, Map<int, DuplicateAction>> duplicateActions, {
    bool retainSourceDiveNumbers = false,
    ImportProgressCallback? onProgress,
    ImportCancellationToken? cancelToken,
  }) async {
    await written;
    return UnifiedImportResult(
      importedCounts: const {ImportEntityType.dives: 1},
      consolidatedCount: 0,
      skippedCount: 0,
      importedDiveIds: const ['d1'],
      fromDeviceDownload: fromWatch,
    );
  }
}

void main() {
  /// The places the weather archive was asked about.
  late List<String?> askedLatitudes;

  setUp(() async {
    askedLatitudes = [];
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(tearDownTestDatabase);

  /// Imports d1, which has a site 11 m away, and returns its site. With
  /// [leaveEarly] the diver closes the wizard while the import runs.
  Future<String?> siteAfterImport(
    WidgetTester tester, {
    required bool fromWatch,
    bool leaveEarly = false,
  }) async {
    final prefs = await tester.runAsync(() async {
      await SiteRepository().createSite(
        const DiveSite(
          id: 'reef',
          name: 'Reef',
          location: GeoPoint(46.5001, 7.5),
        ),
      );
      await DiveRepository().createDive(
        Dive(
          id: 'd1',
          dateTime: DateTime.utc(2026, 7, 1, 13),
          exitLocation: const GeoPoint(46.5, 7.5),
        ),
      );
      return SharedPreferences.getInstance();
    });
    final written = Completer<void>();
    final open = ValueNotifier(true);
    addTearDown(open.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs!),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          weatherHttpClientProvider.overrideWithValue(
            MockClient((request) async {
              askedLatitudes.add(request.url.queryParameters['latitude']);
              return http.Response('', 404);
            }),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ValueListenableBuilder(
            valueListenable: open,
            builder: (context, isOpen, _) => !isOpen
                ? const SizedBox.shrink()
                : Consumer(
                    builder: (context, ref, _) => UnifiedImportWizard(
                      adapter: _WrittenAdapter(
                        ref: ref,
                        fromWatch: fromWatch,
                        written: written.future,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final wizard = ProviderScope.containerOf(
      tester.element(find.byType(PageView)),
      listen: false,
    ).read(importWizardNotifierProvider.notifier)..setBundle(_bundle);

    late Future<void> importing;
    await tester.runAsync(() async {
      importing = wizard.performImport();
      await pumpEventQueue();
    });
    if (leaveEarly) {
      open.value = false;
      await tester.pump();
      expect(find.byType(UnifiedImportWizard), findsNothing);
    }
    return tester.runAsync<String?>(() async {
      written.complete();
      await importing;
      // The weather is not waited for by the import: give it its turn.
      for (var i = 0; i < 40 && fromWatch && askedLatitudes.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await pumpEventQueue();
      return (await DiveRepository().getDiveById('d1'))!.site?.id;
    });
  }

  testWidgets('links a dive read from the watch', (tester) async {
    expect(await siteAfterImport(tester, fromWatch: true), 'reef');
    expect(askedLatitudes, ['46.5001']);
  });

  testWidgets('leaves a dive from a file for the review', (tester) async {
    expect(await siteAfterImport(tester, fromWatch: false), isNull);
    expect(askedLatitudes, isEmpty);
  });

  testWidgets('links it also when the wizard was closed meanwhile', (
    tester,
  ) async {
    expect(
      await siteAfterImport(tester, fromWatch: true, leaveEarly: true),
      'reef',
    );
    expect(askedLatitudes, ['46.5001']);
  });
}
