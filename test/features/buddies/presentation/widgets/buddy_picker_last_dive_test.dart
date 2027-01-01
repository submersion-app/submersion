import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_badge.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/settings/domain/list_arrangements.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The Select Buddies sheet by last dive: one list, newest first, each row
/// with the date (issue #6026).
void main() {
  final now = DateTime.utc(2026);

  BuddyWithDiveCount entry(
    String id,
    String name, {
    int dives = 0,
    DateTime? last,
    bool favorite = false,
  }) => BuddyWithDiveCount(
    buddy: Buddy(
      id: id,
      name: name,
      isFavorite: favorite,
      createdAt: now,
      updatedAt: now,
    ),
    diveCount: dives,
    lastDiveAt: last,
  );

  final jo = entry(
    'jo',
    'Jo Barker',
    dives: 61,
    last: DateTime.utc(2026, 8, 3),
    favorite: true,
  );
  final mia = entry(
    'mia',
    'Mia Karlsson',
    dives: 4,
    last: DateTime.utc(2026, 12, 22),
  );
  final priya = entry(
    'priya',
    'Priya Nair',
    dives: 23,
    last: DateTime.utc(2026, 5, 30),
  );
  final lena = entry('lena', 'Lena Fischer');
  final all = [jo, lena, mia, priya];

  final staff = BuddyGroup(
    id: 'g1',
    diverId: 'd1',
    name: 'Ocean Divers staff',
    diveCenterId: 'c1',
    memberIds: const ['priya'],
    createdAt: now,
    updatedAt: now,
  );

  Future<MockSettingsNotifier> open(
    WidgetTester tester, {
    String? saved,
    List<BuddyWithDiveCount>? buddies,
    List<BuddyWithRole> selected = const [],
    Size size = const Size(640, 1400),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final settings = MockSettingsNotifier(
      AppSettings(listArrangements: ListArrangements(buddyPickerSort: saved)),
    );
    final list = buddies ?? all;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => settings),
          allDiveRolesProvider.overrideWith((ref) async => <DiveRole>[]),
          allBuddiesWithDiveCountProvider.overrideWith((ref) async => list),
          buddySearchWithDiveCountProvider.overrideWith(
            (ref, query) async => [
              for (final b in list)
                if (b.buddy.name.toLowerCase().contains(query.toLowerCase())) b,
            ],
          ),
          buddyGroupsForCenterProvider(
            'c1',
          ).overrideWith((ref) async => [staff]),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: BuddyPicker(
              diveCenterId: 'c1',
              selectedBuddies: selected,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    return settings;
  }

  /// The buddy names as the sheet renders them, top to bottom.
  List<String> names(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      if (tile.title case final BuddyNameWithBadge title) title.buddy.name,
  ];

  Finder inRow(String name, String text) => find.descendant(
    of: find.widgetWithText(ListTile, name),
    matching: find.text(text),
  );

  Future<void> pick(WidgetTester tester, String from, String to) async {
    await tester.tap(find.text('Sort: $from'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, to));
    await tester.pumpAndSettle();
  }

  const byLastDive = [
    'Mia Karlsson',
    'Jo Barker',
    'Priya Nair',
    'Lena Fischer',
  ];

  testWidgets('picking Last Dive gives one list, newest first, and saves it', (
    tester,
  ) async {
    final settings = await open(tester);
    expect(find.text('Favorites'), findsOneWidget);
    expect(find.text('Ocean Divers staff'), findsOneWidget);

    await pick(tester, 'Dive Count', 'Last Dive');

    expect(names(tester), byLastDive);
    expect(find.text('Favorites'), findsNothing);
    expect(find.text('Ocean Divers staff'), findsNothing);
    expect(
      settings.state.listArrangements.buddyPickerSort,
      'lastDive:descending',
    );
    expect(settings.state.listArrangements.buddySort, isNull);
  });

  testWidgets('picking an order goes back to the top of the list', (
    tester,
  ) async {
    await open(
      tester,
      buddies: [
        for (var i = 10; i < 70; i++)
          entry(
            'b$i',
            'Diver $i',
            dives: 80 - i,
            last: DateTime.utc(2026, 1, i),
          ),
      ],
    );
    final list = find.byType(ListView).last;
    await tester.drag(list, const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(names(tester), isNot(contains('Diver 10')));

    await pick(tester, 'Dive Count', 'Last Dive');

    expect(names(tester).first, 'Diver 69');
  });

  testWidgets('a saved order is there when the sheet opens', (tester) async {
    await open(tester, saved: 'lastDive:descending');
    expect(find.text('Sort: Last Dive'), findsOneWidget);
    expect(names(tester), byLastDive);
  });

  testWidgets('rows show the last dive date in place of the count', (
    tester,
  ) async {
    await open(tester, saved: 'lastDive:descending');
    expect(inRow('Mia Karlsson', 'Dec 22, 2026'), findsOneWidget);
    expect(inRow('Jo Barker', 'Aug 3, 2026'), findsOneWidget);
    expect(find.textContaining('dives'), findsNothing);
    // The row reads as one node, so the date says what it is.
    expect(
      find.bySemanticsLabel(RegExp('Last Dive: Dec 22, 2026')),
      findsOneWidget,
    );
  });

  testWidgets('dive count and name rows keep the count and the favorites', (
    tester,
  ) async {
    await open(tester);
    expect(inRow('Mia Karlsson', '4 dives'), findsOneWidget);
    expect(find.textContaining('2026'), findsNothing);

    await pick(tester, 'Dive Count', 'Name');
    expect(find.text('Favorites'), findsOneWidget);
    expect(inRow('Mia Karlsson', '4 dives'), findsOneWidget);
    expect(find.textContaining('2026'), findsNothing);
  });

  testWidgets('buddies with no dives read A to Z with no date', (tester) async {
    await open(
      tester,
      saved: 'lastDive:descending',
      buddies: [entry('z', 'Zoe'), entry('a', 'Al')],
    );
    expect(names(tester), ['Al', 'Zoe']);
    expect(find.textContaining(RegExp(r'\d')), findsNothing);
  });

  testWidgets('changing the order keeps the search', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'r');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    // The favorite leads, then by count.
    expect(names(tester), [
      'Jo Barker',
      'Priya Nair',
      'Mia Karlsson',
      'Lena Fischer',
    ]);

    await pick(tester, 'Dive Count', 'Last Dive');
    expect(names(tester), byLastDive);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'r',
    );
  });

  testWidgets('a picked buddy keeps its check mark, role and date', (
    tester,
  ) async {
    await open(
      tester,
      saved: 'lastDive:descending',
      selected: [
        BuddyWithRole(buddy: mia.buddy, roles: [DiveRole.builtInBuddy()]),
      ],
    );
    final row = find.widgetWithText(ListTile, 'Mia Karlsson');
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.byType(Chip)),
      findsOneWidget,
    );
    expect(inRow('Mia Karlsson', 'Dec 22, 2026'), findsOneWidget);
  });

  testWidgets('large text puts the date under the name, not beside it', (
    tester,
  ) async {
    // Beside the name, a date this wide leaves it one letter per line.
    await open(
      tester,
      saved: 'lastDive:descending',
      size: const Size(390, 2400),
      textScale: 2,
      selected: [
        BuddyWithRole(buddy: jo.buddy, roles: [DiveRole.builtInBuddy()]),
      ],
    );
    for (final (name, date) in [
      ('Mia Karlsson', 'Dec 22, 2026'),
      ('Jo Barker', 'Aug 3, 2026'),
    ]) {
      final title = tester.getRect(
        find.descendant(
          of: find.widgetWithText(ListTile, name),
          matching: find.byType(BuddyName),
        ),
      );
      final stat = tester.getRect(inRow(name, date));
      expect(stat.top, greaterThanOrEqualTo(title.bottom), reason: name);
      expect(stat.left, title.left, reason: name);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('normal text keeps the date beside the name', (tester) async {
    await open(
      tester,
      saved: 'lastDive:descending',
      size: const Size(320, 1400),
    );
    final title = tester.getRect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Mia Karlsson'),
        matching: find.byType(BuddyName),
      ),
    );
    final stat = tester.getRect(inRow('Mia Karlsson', 'Dec 22, 2026'));
    expect(stat.left, greaterThanOrEqualTo(title.right));
    expect(stat.center.dy, closeTo(title.center.dy, 4));
  });

  testWidgets('a buddy with no dives leaves the row end to the name', (
    tester,
  ) async {
    await open(tester, buddies: [entry('z', 'Zoe')]);
    final row = find.widgetWithText(ListTile, 'Zoe');
    expect(tester.widget<ListTile>(row).trailing, isNull);

    await pick(tester, 'Dive Count', 'Last Dive');
    expect(tester.widget<ListTile>(row).trailing, isNull);
  });

  group('leaving the open sort menu', () {
    final options = find.byType(MenuItemButton);

    /// Opens the sheet with Jo already picked, and its sort menu.
    Future<void> openMenu(WidgetTester tester) async {
      await open(
        tester,
        selected: [
          BuddyWithRole(buddy: jo.buddy, roles: [DiveRole.builtInBuddy()]),
        ],
      );
      await tester.tap(find.text('Sort: Dive Count'));
      await tester.pumpAndSettle();
      expect(options, findsNWidgets(3));
    }

    /// The menu is gone, and the sheet is as it was: Jo still picked, no
    /// role sheet on top.
    void expectOnlyMenuClosed() {
      expect(options, findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(inRow('Jo Barker', 'Buddy'), findsOneWidget);
    }

    testWidgets('back closes the menu, then the sheet', (tester) async {
      await openMenu(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('Escape closes only the menu', (tester) async {
      await openMenu(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();
    });

    testWidgets('Escape closes only the menu when the keyboard opened it', (
      tester,
    ) async {
      await open(
        tester,
        selected: [
          BuddyWithRole(buddy: jo.buddy, roles: [DiveRole.builtInBuddy()]),
        ],
      );
      Focus.of(tester.element(find.text('Sort: Dive Count'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(options, findsNWidgets(3));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();
    });

    testWidgets('a tap to open it leaves the search field its focus', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      final search = tester.state<EditableTextState>(find.byType(EditableText));
      expect(search.widget.focusNode.hasFocus, isTrue);

      await tester.tap(find.text('Sort: Dive Count'));
      await tester.pumpAndSettle();
      expect(options, findsNWidgets(3));
      expect(search.widget.focusNode.hasFocus, isTrue);
    });

    testWidgets('a tap on a row or above the sheet does nothing else', (
      tester,
    ) async {
      await openMenu(tester);
      // On a picked buddy, a tap that got through would remove them.
      final row = find.widgetWithText(ListTile, 'Jo Barker');
      await tester.tapAt(tester.getTopLeft(row) + const Offset(80, 20));
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();

      await tester.tap(find.text('Sort: Dive Count'));
      await tester.pumpAndSettle();
      expect(options, findsNWidgets(3));
      await tester.tapAt(const Offset(30, 60));
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();
    });
  });

  testWidgets('a long title stays on one line beside Done', (tester) async {
    // A second line would come out of the list's height, which large text on
    // a small phone has none of to spare.
    await open(tester, size: const Size(320, 700));
    final title = tester.getRect(find.text('Select Buddies'));
    final done = tester.getRect(find.widgetWithText(TextButton, 'Done'));
    expect(title.height, lessThanOrEqualTo(done.height));
    expect(title.right, lessThanOrEqualTo(done.left));
    expect(done.right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long name beside a date fits a 320 px phone', (tester) async {
    await open(
      tester,
      saved: 'lastDive:descending',
      size: const Size(320, 700),
      buddies: [
        entry(
          'long',
          'Maximiliane Oberhauser-Lindqvist',
          dives: 1204,
          last: DateTime.utc(2026, 12, 22),
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Dec 22, 2026'), findsOneWidget);
  });
}
