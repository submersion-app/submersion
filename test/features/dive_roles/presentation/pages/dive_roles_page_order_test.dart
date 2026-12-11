import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/pages/dive_roles_page.dart';
import 'package:submersion/features/dive_roles/presentation/widgets/dive_role_tile.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/built_in_show_column.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Settings > Dive Roles in the diver's own order (issue #5581).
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
      'INSERT INTO dive_roles (id, diver_id, name, is_built_in, sort_order, '
      "created_at, updated_at) VALUES ('captain', 'diver-1', 'Boat Captain', "
      '0, 100, 1000, 1000)',
    );
    diverIdNotifier = MockCurrentDiverIdNotifier();
    await diverIdNotifier.setCurrentDiver('diver-1');
    settings = MockSettingsNotifier();
  });

  tearDown(tearDownTestDatabase);

  Future<void> pump(WidgetTester tester) async {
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
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiveRolesPage(),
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
    final handle = find.byKey(diveRoleDragHandleKey(id));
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
      tester.widget<IconButton>(find.byKey(const Key('dive-roles-reset')));

  testWidgets('rows start in the default order: built-ins, then custom', (
    tester,
  ) async {
    await pump(tester);
    final titles = rowTitles(tester);
    expect(titles.first, 'Buddy');
    expect(titles.last, 'Boat Captain');
    expect(titles, hasLength(DiveRole.builtInIds.length + 1));
    // One list: the Show column header stays above the switches.
    expect(find.byType(BuiltInShowColumnHeader), findsOneWidget);
  });

  testWidgets('dragging a row writes the whole displayed order', (
    tester,
  ) async {
    await pump(tester);
    final count = rowTitles(tester).length;

    await dragToTop(tester, 'captain');

    final order = settings.state.diveRoleOrder!;
    expect(order.first, 'captain');
    expect(order, hasLength(count));
    expect(rowTitles(tester).first, 'Boat Captain');
  });

  testWidgets('dragging while a built-in is hidden keeps it in the order', (
    tester,
  ) async {
    await settings.setBuiltInHidden(BuiltInCatalog.diveRoles, 'solo', true);
    await pump(tester);

    await dragToTop(tester, 'captain');

    expect(settings.state.diveRoleOrder, contains('solo'));
    expect(rowTitles(tester), contains('Solo'));
  });

  testWidgets('reset is disabled until the diver reorders', (tester) async {
    await pump(tester);
    expect(resetButton(tester).onPressed, isNull);

    await settings.setDiveRoleOrder(const ['student']);
    await tester.pumpAndSettle();
    expect(resetButton(tester).onPressed, isNotNull);
  });

  testWidgets('reset returns to the default order and Undo restores it', (
    tester,
  ) async {
    await settings.setDiveRoleOrder(const ['captain', 'student']);
    await pump(tester);
    expect(rowTitles(tester).take(2), ['Boat Captain', 'Student']);

    await tester.tap(find.byKey(const Key('dive-roles-reset')));
    await tester.pumpAndSettle();
    expect(settings.state.diveRoleOrder, isNull);
    expect(rowTitles(tester).first, 'Buddy');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(settings.state.diveRoleOrder, ['captain', 'student']);
    expect(rowTitles(tester).take(2), ['Boat Captain', 'Student']);
  });

  testWidgets('Undo after a switch to another diver changes nothing', (
    tester,
  ) async {
    await settings.setDiveRoleOrder(const ['captain', 'student']);
    await pump(tester);

    await tester.tap(find.byKey(const Key('dive-roles-reset')));
    await tester.pumpAndSettle();
    await diverIdNotifier.setCurrentDiver('diver-2');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(settings.state.diveRoleOrder, isNull);
  });

  testWidgets('custom rows keep rename and delete, built-ins their switch', (
    tester,
  ) async {
    await pump(tester);
    final custom = find.widgetWithText(ListTile, 'Boat Captain');
    expect(
      find.descendant(of: custom, matching: find.byIcon(Icons.edit_outlined)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: custom, matching: find.byIcon(Icons.delete_outline)),
      findsOneWidget,
    );
    expect(
      find.byKey(builtInShowSwitchKey(BuiltInCatalog.diveRoles, 'student')),
      findsOneWidget,
    );
  });

  testWidgets('every row has a labelled drag handle', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(
      find.bySemanticsLabel(RegExp(r'^Reorder Student\b')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Reorder Boat Captain\b')),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
