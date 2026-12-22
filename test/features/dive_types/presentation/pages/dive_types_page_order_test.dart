import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/pages/dive_types_page.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/dive_types/presentation/widgets/dive_type_tile.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/built_in_show_column.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Answers like the real database does: after a frame or more, so the page
/// shows its loading state while a reload runs.
class _SlowDiveTypeRepository extends DiveTypeRepository {
  @override
  Future<List<DiveTypeEntity>> getAllDiveTypes({String? diverId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return super.getAllDiveTypes(diverId: diverId);
  }
}

/// Settings > Dive Types in the diver's own order (issue #5418).
void main() {
  late MockCurrentDiverIdNotifier diverIdNotifier;
  late MockSettingsNotifier settings;

  setUp(() async {
    await setUpTestDatabase();
    final db = DatabaseService.instance.database;
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('diver-1', 'Test Diver', 1000, 1000)",
    );
    await db.customStatement(
      'INSERT INTO dive_types (id, diver_id, name, is_built_in, sort_order, '
      "created_at, updated_at) VALUES ('kelp', 'diver-1', 'Kelp forest', 0, "
      '99, 1000, 1000)',
    );
    diverIdNotifier = MockCurrentDiverIdNotifier();
    await diverIdNotifier.setCurrentDiver('diver-1');
    settings = MockSettingsNotifier();
  });

  tearDown(tearDownTestDatabase);

  Future<void> pump(
    WidgetTester tester, {
    DiveTypeRepository? repository,
  }) async {
    // Tall enough that every row is on screen and clear of the FAB.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentDiverIdProvider.overrideWith((ref) => diverIdNotifier),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => 'diver-1',
          ),
          settingsProvider.overrideWith((ref) => settings),
          if (repository != null)
            diveTypeRepositoryProvider.overrideWithValue(repository),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiveTypesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> rowTitles(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      if (tile.title case final Text title) title.data!,
  ];

  /// Drags [id]'s handle to the top of the list.
  Future<void> dragToTop(WidgetTester tester, String id) async {
    final handle = find.byKey(diveTypeDragHandleKey(id));
    final top = tester.getTopLeft(find.byType(ListTile).first);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    // Past the first row's top, so the dragged row clears its midpoint.
    final target = top.dy - 80 - tester.getCenter(handle).dy;
    for (var i = 1; i <= 10; i++) {
      await gesture.moveBy(Offset(0, target / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  IconButton resetButton(WidgetTester tester) =>
      tester.widget<IconButton>(find.byKey(const Key('dive-types-reset')));

  testWidgets('rows are alphabetical, built-in and custom mixed', (
    tester,
  ) async {
    await pump(tester);
    final titles = rowTitles(tester);
    expect(titles, [...titles]..sort(compareTextForSort));
    expect(titles.indexOf('Kelp forest'), titles.indexOf('Ice') + 1);
    // One list: no Custom and Built-in sections, but the Show column header
    // stays above the switches.
    expect(find.text('Custom Dive Types'), findsNothing);
    expect(find.text('Built-in Dive Types'), findsNothing);
    expect(find.byType(BuiltInShowColumnHeader), findsOneWidget);
  });

  testWidgets('dragging a row writes the whole displayed order', (
    tester,
  ) async {
    await pump(tester);
    final count = rowTitles(tester).length;

    await dragToTop(tester, 'wreck');

    final order = settings.state.diveTypeOrder!;
    expect(order.first, 'wreck');
    expect(order, hasLength(count));
    expect(rowTitles(tester).first, 'Wreck');
  });

  testWidgets('dragging while a built-in is hidden keeps it in the order', (
    tester,
  ) async {
    await settings.setBuiltInHidden(BuiltInCatalog.diveTypes, 'night', true);
    await pump(tester);

    await dragToTop(tester, 'kelp');

    expect(settings.state.diveTypeOrder, contains('night'));
    expect(rowTitles(tester), contains('Night'));
  });

  testWidgets('reset is disabled until the diver reorders', (tester) async {
    await pump(tester);
    expect(resetButton(tester).onPressed, isNull);

    await settings.setDiveTypeOrder(const ['wreck']);
    await tester.pumpAndSettle();
    expect(resetButton(tester).onPressed, isNotNull);
  });

  testWidgets('reset returns to alphabetical and Undo restores the order', (
    tester,
  ) async {
    await settings.setDiveTypeOrder(const ['wreck', 'boat']);
    await pump(tester);
    expect(rowTitles(tester).take(2), ['Wreck', 'Boat']);

    await tester.tap(find.byKey(const Key('dive-types-reset')));
    await tester.pumpAndSettle();
    expect(settings.state.diveTypeOrder, isNull);
    final titles = rowTitles(tester);
    expect(titles, [...titles]..sort(compareTextForSort));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(settings.state.diveTypeOrder, ['wreck', 'boat']);
    expect(rowTitles(tester).take(2), ['Wreck', 'Boat']);
  });

  testWidgets('custom rows still delete and built-in rows keep their switch', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Kelp forest'),
        matching: find.byIcon(Icons.delete_outline),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(builtInShowSwitchKey(BuiltInCatalog.diveTypes, 'wreck')),
      findsOneWidget,
    );
  });

  testWidgets('deleting a custom type still confirms with a snack bar', (
    tester,
  ) async {
    // The reload after the delete takes real time, so the list goes through
    // its loading state and the deleted row's own context is gone.
    await pump(tester, repository: _SlowDiveTypeRepository());
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Kelp forest'),
        matching: find.byIcon(Icons.delete_outline),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    // Let a frame show the loading state before the reload answers.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpAndSettle();

    expect(rowTitles(tester), isNot(contains('Kelp forest')));
    expect(find.text('Deleted "Kelp forest"'), findsOneWidget);
  });

  testWidgets('every row has a labelled drag handle', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    // The handle's label merges into its row, so a screen reader announces
    // it with the type's name.
    expect(find.bySemanticsLabel(RegExp(r'^Reorder Wreck\b')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Reorder Kelp forest\b')),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
