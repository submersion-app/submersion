import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_types/presentation/pages/site_types_page.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Settings > Site Types: which dive types each site type adds (issue
/// #2026), edited from a sheet opened on the row.
void main() {
  late MockCurrentDiverIdNotifier diverIdNotifier;

  setUp(() async {
    await setUpTestDatabase();
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('diver-1', 'Test Diver', 1000, 1000)",
    );
    diverIdNotifier = MockCurrentDiverIdNotifier();
    await diverIdNotifier.setCurrentDiver('diver-1');
  });

  tearDown(tearDownTestDatabase);

  Future<void> pump(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
    String? diverId = 'diver-1',
    List<Object> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentDiverIdProvider.overrideWith((ref) => diverIdNotifier),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(settings),
          ),
          ...overrides,
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SiteTypesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String siteType) async {
    await tester.tap(find.widgetWithText(ListTile, siteType));
    await tester.pumpAndSettle();
  }

  FilterChip chip(WidgetTester tester, String label) => tester.widget(
    find.ancestor(of: find.text(label), matching: find.byType(FilterChip)),
  );

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  Future<List<Map<String, Object?>>> rows() async => [
    for (final r
        in await DatabaseService.instance.database
            .customSelect(
              'SELECT site_type_id, dive_type_id, linked FROM site_type_dive_types',
            )
            .get())
      r.data,
  ];

  testWidgets('a row names the dive types its type adds', (tester) async {
    await pump(tester);
    final wreckRow = find.widgetWithText(ListTile, 'Wreck');
    expect(
      find.descendant(
        of: wreckRow,
        matching: find.textContaining('Adds Wreck'),
      ),
      findsOneWidget,
    );
    final reefRow = find.widgetWithText(ListTile, 'Reef');
    expect(
      find.descendant(
        of: reefRow,
        matching: find.textContaining('Adds no dive types'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the sheet opens with the name match ticked and marked', (
    tester,
  ) async {
    await pump(tester);
    await open(tester, 'Wreck');

    expect(find.text('Dive types for Wreck'), findsOneWidget);
    expect(chip(tester, 'Wreck').selected, isTrue);
    expect(chip(tester, 'Night').selected, isFalse);
    expect(find.textContaining('Matches by name'), findsOneWidget);
  });

  testWidgets('unticking the name match stores it and the row says so', (
    tester,
  ) async {
    await pump(tester);
    await open(tester, 'Wreck');
    await tester.tap(find.widgetWithText(FilterChip, 'Wreck'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(await tester.runAsync(rows), [
      {'site_type_id': 'wreck', 'dive_type_id': 'wreck', 'linked': 0},
    ]);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Wreck'),
        matching: find.textContaining('Adds no dive types'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('ticking a dive type on a type the names do not match', (
    tester,
  ) async {
    await pump(tester);
    await open(tester, 'Quarry');
    await tester.tap(find.widgetWithText(FilterChip, 'Training'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(await tester.runAsync(rows), [
      {'site_type_id': 'quarry', 'dive_type_id': 'training', 'linked': 1},
    ]);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Quarry'),
        matching: find.textContaining('Adds Training'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a mapping that cannot be read says so, not a spinner', (
    tester,
  ) async {
    await pump(
      tester,
      overrides: [
        siteTypeDiveTypeLinksProvider.overrideWith(
          (ref) => Future.error(StateError('unreadable')),
        ),
      ],
    );
    await tester.tap(find.widgetWithText(ListTile, 'Wreck'));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a hidden dive type shows only while it is linked', (
    tester,
  ) async {
    await pump(
      tester,
      settings: const AppSettings(
        hiddenBuiltInIds: {
          'diveTypes': {'wreck', 'night'},
        },
      ),
    );
    await open(tester, 'Wreck');

    expect(chip(tester, 'Wreck (hidden)').selected, isTrue);
    expect(find.widgetWithText(FilterChip, 'Night'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'Night (hidden)'), findsNothing);
  });

  testWidgets('Cancel stores nothing', (tester) async {
    await pump(tester);
    await open(tester, 'Wreck');
    await tester.tap(find.widgetWithText(FilterChip, 'Wreck'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(await tester.runAsync(rows), isEmpty);
  });

  testWidgets('without a diver the sheet stays open and says so', (
    tester,
  ) async {
    await pump(tester, diverId: null);
    await open(tester, 'Quarry');
    await tester.tap(find.widgetWithText(FilterChip, 'Training'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Dive types for Quarry'), findsOneWidget);
    expect(await tester.runAsync(rows), isEmpty);
  });
}
