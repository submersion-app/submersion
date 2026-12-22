import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/picked_import_file.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';
import 'package:submersion/features/universal_import/presentation/widgets/file_triage_step.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

PickedImportFile file(
  String name,
  ImportFormat format,
  ImportFileStatus status,
) {
  return PickedImportFile(
    name: name,
    path: '/tmp/$name',
    detection: DetectionResult(format: format, confidence: 1),
    status: status,
  );
}

void main() {
  // Several Suunto exports picked together are all excluded from the batch;
  // triage must offer the Suunto importer instead of a CSV-only dead end
  // (#1445).
  testWidgets('offers the Suunto importer for excluded Suunto exports', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([
          file('a.json', ImportFormat.suuntoJson, ImportFileStatus.excludedCsv),
          file('b.json', ImportFormat.suuntoJson, ImportFileStatus.excludedCsv),
        ]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('triage-import-with-suunto')),
      findsOneWidget,
    );
    expect(find.text('Import with Suunto importer'), findsOneWidget);
    expect(find.textContaining('CSV files'), findsNothing);
  });

  // A browser pick has no path, only the bytes it was read into (#5439).
  testWidgets('offers the Suunto importer for path-less picks', (tester) async {
    PickedImportFile inMemory(String name) => PickedImportFile(
      name: name,
      bytes: Uint8List.fromList('{}'.codeUnits),
      detection: const DetectionResult(
        format: ImportFormat.suuntoJson,
        confidence: 1,
      ),
      status: ImportFileStatus.excludedCsv,
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([inMemory('a.json'), inMemory('b.json')]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('triage-import-with-suunto')),
      findsOneWidget,
    );
  });

  // A hand-off file is excluded from the batch like a CSV, but it is not a
  // CSV: its row names its own format (#1445).
  testWidgets('labels an excluded hand-off file by its own format', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([
          file('a.fit', ImportFormat.fit, ImportFileStatus.pending),
          file(
            'nautic.json',
            ImportFormat.suuntoJson,
            ImportFileStatus.excludedCsv,
          ),
          file(
            '005.DAT.csv',
            ImportFormat.navTrack,
            ImportFileStatus.excludedCsv,
          ),
        ]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(find.text('Import individually (Suunto JSON)'), findsOneWidget);
    expect(
      find.text('Import individually (Navigation console log)'),
      findsOneWidget,
    );
    expect(find.text('Import individually (CSV)'), findsNothing);
  });

  // "Navigation console log" describes a kind of device rather than naming a
  // product, so unlike the other format names it is translated.
  testWidgets('names a navigation console log in the diver\'s language', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([
          file('013.DAT', ImportFormat.navTrack, ImportFileStatus.pending),
          file(
            '005.DAT.csv',
            ImportFormat.navTrack,
            ImportFileStatus.excludedCsv,
          ),
        ]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(find.text('Navigationskonsolen-Protokoll'), findsOneWidget);
    expect(
      find.text('Einzeln importieren (Navigationskonsolen-Protokoll)'),
      findsOneWidget,
    );
    expect(find.textContaining('Navigation console log'), findsNothing);
  });

  testWidgets('lists files with format names and greys excluded ones', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([
          file('a.fit', ImportFormat.fit, ImportFileStatus.pending),
          file('b.csv', ImportFormat.csv, ImportFileStatus.excludedCsv),
          file('c.xyz', ImportFormat.unknown, ImportFileStatus.unsupported),
        ]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(find.text('a.fit'), findsOneWidget);
    expect(find.text('Garmin FIT'), findsOneWidget);
    expect(find.text('Import individually (CSV)'), findsOneWidget);
    expect(find.text('Unsupported format'), findsOneWidget);
    expect(find.text('1 file ready to import'), findsOneWidget);
  });

  testWidgets(
    'shows CSV-specific "all excluded" copy when a CSV was excluded',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(universalImportNotifierProvider.notifier)
          .debugSetFilesForTest([
            file('a.csv', ImportFormat.csv, ImportFileStatus.excludedCsv),
            file('b.xyz', ImportFormat.unknown, ImportFileStatus.unsupported),
          ]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: FileTriageStep()),
          ),
        ),
      );

      // The CSV-specific guidance ("one at a time") is relevant here.
      expect(find.textContaining('one at a time'), findsOneWidget);
    },
  );

  testWidgets('shows format-neutral empty copy when nothing is CSV-excluded', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([
          file('a.xyz', ImportFormat.unknown, ImportFileStatus.unsupported),
          file('b.uddf', ImportFormat.uddf, ImportFileStatus.failed),
        ]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    // No CSV was excluded, so the misleading "one at a time" copy must not show.
    expect(
      find.text('None of the selected files can be imported.'),
      findsOneWidget,
    );
    expect(find.textContaining('one at a time'), findsNothing);
  });

  testWidgets('parsed and failed tiles render their status', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(universalImportNotifierProvider.notifier)
        .debugSetFilesForTest([
          file('done.fit', ImportFormat.fit, ImportFileStatus.parsed),
          const PickedImportFile(
            name: 'oops.uddf',
            path: '/tmp/oops.uddf',
            detection: DetectionResult(
              format: ImportFormat.uddf,
              confidence: 1,
            ),
            status: ImportFileStatus.failed,
            error: 'broken',
          ),
        ]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(find.text('done.fit'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.text('Could not be read'), findsOneWidget);
  });

  testWidgets('shows parse progress and cancel while loading', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(universalImportNotifierProvider.notifier);
    notifier.debugSetFilesForTest([
      file('a.fit', ImportFormat.fit, ImportFileStatus.pending),
      file('b.fit', ImportFormat.fit, ImportFileStatus.pending),
    ]);
    // Simulate an in-progress batch parse.
    notifier.state = notifier.state.copyWith(
      isLoading: true,
      parseCurrent: 1,
      parseTotal: 2,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('Parsing file 1 of 2'), findsOneWidget);

    // Tapping cancel flips the cooperative cancel flag.
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    // No exception; the flag is internal, so just assert the button existed.
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('surfaces a parse error instead of the "all excluded" message', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(universalImportNotifierProvider.notifier);
    notifier.debugSetFilesForTest([
      file('a.fit', ImportFormat.fit, ImportFileStatus.failed),
    ]);
    notifier.state = notifier.state.copyWith(
      error: 'No data could be parsed from the selected files',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FileTriageStep()),
        ),
      ),
    );

    expect(
      find.text('No data could be parsed from the selected files'),
      findsOneWidget,
    );
    expect(find.textContaining('None of the selected files'), findsNothing);
  });
}
