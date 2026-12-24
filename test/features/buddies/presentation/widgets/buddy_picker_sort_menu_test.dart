import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker_sort_menu.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The Select Buddies sheet offers its orders in a menu (issue #6026).
void main() {
  Future<List<BuddySortField>> pump(
    WidgetTester tester, {
    BuddySortField current = BuddySortField.diveCount,
    Locale locale = const Locale('en'),
  }) async {
    final picks = <BuddySortField>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: BuddyPickerSortMenu(current: current, onSelected: picks.add),
          ),
        ),
      ),
    );
    return picks;
  }

  Finder option(String label) => find.widgetWithText(MenuItemButton, label);

  testWidgets('the button names the current order and hides the others', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Sort: Dive Count'), findsOneWidget);
    expect(find.byType(MenuItemButton), findsNothing);
  });

  testWidgets('the menu lists dive count, name and last dive in order', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Sort: Dive Count'));
    await tester.pumpAndSettle();

    double top(String label) => tester.getTopLeft(option(label)).dy;
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    expect(top('Dive Count'), lessThan(top('Name')));
    expect(top('Name'), lessThan(top('Last Dive')));
  });

  testWidgets('only the current order is marked', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, current: BuddySortField.lastDive);
    await tester.tap(find.text('Sort: Last Dive'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: option('Last Dive'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(
      tester.getSemantics(option('Last Dive')),
      isSemantics(isSelected: true),
    );
    expect(tester.getSemantics(option('Name')), isSemantics(isSelected: false));
    handle.dispose();
  });

  testWidgets('picking an order reports it and closes the menu', (
    tester,
  ) async {
    final picks = await pump(tester);
    await tester.tap(find.text('Sort: Dive Count'));
    await tester.pumpAndSettle();
    await tester.tap(option('Last Dive'));
    await tester.pumpAndSettle();

    expect(picks, [BuddySortField.lastDive]);
    expect(find.byType(MenuItemButton), findsNothing);
  });

  group('from the keyboard', () {
    bool isFocused(WidgetTester tester, Finder label) =>
        Focus.of(tester.element(label)).hasPrimaryFocus;

    Finder label(String text) =>
        find.descendant(of: option(text), matching: find.text(text));

    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    /// Opens the menu with Enter on the focused button.
    Future<void> openMenu(WidgetTester tester) async {
      await press(tester, LogicalKeyboardKey.tab);
      expect(isFocused(tester, find.textContaining('Sort: ')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(MenuItemButton), findsNWidgets(3));
    }

    testWidgets('the menu opens on the current order', (tester) async {
      await pump(tester, current: BuddySortField.name);
      await openMenu(tester);
      expect(isFocused(tester, label('Name')), isTrue);
    });

    testWidgets('arrows move between the orders and Enter picks one', (
      tester,
    ) async {
      final picks = await pump(tester);
      await openMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(isFocused(tester, label('Name')), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);

      expect(picks, [BuddySortField.lastDive]);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(isFocused(tester, find.textContaining('Sort: ')), isTrue);
    });

    testWidgets('Escape goes back to the button', (tester) async {
      final picks = await pump(tester);
      await openMenu(tester);
      await press(tester, LogicalKeyboardKey.escape);

      expect(picks, isEmpty);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(isFocused(tester, find.textContaining('Sort: ')), isTrue);
    });
  });

  // A menu too wide for the screen is clipped without an error, so these
  // measure where it lands.
  for (final code in ['de', 'es', 'ar']) {
    for (final textScale in [1.0, 2.0, 3.0]) {
      testWidgets('the menu stays on a 320 px phone in $code at $textScale x '
          'text', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 900);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester, locale: Locale(code));
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();

        final options = find.byType(MenuItemButton);
        expect(options, findsNWidgets(3));
        for (final part in [options, find.byIcon(Icons.check)]) {
          for (var i = 0; i < part.evaluate().length; i++) {
            final rect = tester.getRect(part.at(i));
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(320));
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
