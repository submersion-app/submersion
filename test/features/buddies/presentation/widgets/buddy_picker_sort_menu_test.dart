import 'package:flutter/material.dart';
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

  for (final code in ['de', 'es', 'ar']) {
    testWidgets('the longest labels fit a 320 px phone in $code', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      addTearDown(tester.view.reset);
      await pump(tester, locale: Locale(code));
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  }
}
