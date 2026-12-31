import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

import '../../../helpers/keyboard_navigation_contract.dart';

/// A list host whose current key follows taps and keyboard moves, the way a
/// master-detail list follows its selected id.
class _Host extends StatefulWidget {
  const _Host({
    required this.keys,
    this.initial,
    this.log,
    this.onExpand,
    this.onCollapse,
    this.tapSelects = true,
    this.moveLag,
    this.echoMoves = true,
    this.rowHeight,
    this.resync,
    super.key,
  });

  final List<String> keys;

  /// False for a row whose tap does not make it current, like a group header
  /// or a list with no highlight of its own.
  final bool tapSelects;

  /// When set, a keyboard move only comes back as the current key after this
  /// delay, the way a split view's URL selection catches up a frame or two
  /// later.
  final Duration? moveLag;

  /// False for a list whose moves never come back as the current key, like
  /// a section list at phone width.
  final bool echoMoves;

  /// Each row's height by index; 40 for every row when null.
  final double Function(int index)? rowHeight;

  /// Told when the host refused a move, so the cursor goes back.
  final Listenable? resync;
  final String? initial;
  final List<String>? log;
  final ValueChanged<String>? onExpand;
  final String? Function(String key)? onCollapse;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String? current = widget.initial;

  /// Makes [key] current from outside the list, as a deep link would.
  void select(String key) => setState(() => current = key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('before')),
            Expanded(
              child: KeyboardListNavigator(
                keys: widget.keys,
                currentKey: current,
                onMove: (key) {
                  widget.log?.add('move:$key');
                  final lag = widget.moveLag;
                  if (!widget.echoMoves) return;
                  if (lag == null) {
                    setState(() => current = key);
                  } else {
                    Future<void>.delayed(lag, () {
                      if (mounted) setState(() => current = key);
                    });
                  }
                },
                onActivate: (key) => widget.log?.add('activate:$key'),
                onExpand: widget.onExpand,
                onCollapse: widget.onCollapse,
                resync: widget.resync,
                child: ListView(
                  children: [
                    for (final (index, key) in widget.keys.indexed)
                      KeyboardListItem(
                        navigationKey: key,
                        child: InkWell(
                          key: ValueKey('row-$key'),
                          onTap: () {
                            if (widget.tapSelects) {
                              setState(() => current = key);
                            }
                          },
                          child: SizedBox(
                            height: widget.rowHeight?.call(index) ?? 40,
                            child: Text(key),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            TextButton(onPressed: () {}, child: const Text('after')),
          ],
        ),
      ),
    );
  }
}

Future<void> _focusList(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('row-a')));
  await tester.pumpAndSettle();
}

FocusNode? get _primary => FocusManager.instance.primaryFocus;

/// Finds [text] inside whatever currently holds primary focus.
Finder _focusedHolds(String text) {
  final focused = _primary?.context;
  return find.descendant(
    of: find.byElementPredicate((e) => identical(e, focused)),
    matching: find.text(text),
  );
}

/// Finds [key]'s row.
Finder _row(String key) => find.byWidgetPredicate(
  (widget) => widget is KeyboardListItem && widget.navigationKey == key,
);

/// A host's row paints only its text, so a rectangle or path drawn within it
/// is an outline around the row, like the focus ring #3438 removed.
final Matcher _paintsNoOutline = allOf([
  for (final method in const [#drawRect, #drawRRect, #drawDRRect, #drawPath])
    paintsExactlyCountTimes(method, 0),
]);

void main() {
  // A split view can refuse a move (unsaved work in its pane, the diver
  // keeps it): the cursor goes back to the row that stayed current
  // (issue #4527).
  testWidgets('a refused move takes the cursor back to the current key', (
    tester,
  ) async {
    final log = <String>[];
    final resync = ChangeNotifier();
    addTearDown(resync.dispose);
    await tester.pumpWidget(
      _Host(
        keys: const ['a', 'b', 'c'],
        log: log,
        initial: 'a',
        echoMoves: false,
        resync: resync,
      ),
    );
    await _focusList(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    resync.notifyListeners();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'move:b']);
  });

  testWidgets('Down and Up move from the current key and report it', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b', 'c'], log: log));
    await _focusList(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'move:c', 'move:b']);
  });

  testWidgets('a single mouse click runs the row\'s tap', (tester) async {
    // A click right after keyboard use, too: nothing about the row may
    // change mid-click, or the tap still in progress is lost and every row
    // needs a second click to open (#3208).
    useDesktopFocusHighlighting();
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KeyboardListNavigator(
            keys: const ['a', 'b'],
            currentKey: null,
            onMove: (_) {},
            child: ListView(
              children: [
                for (final key in const ['a', 'b'])
                  KeyboardListItem(
                    navigationKey: key,
                    child: InkWell(
                      key: ValueKey('row-$key'),
                      onTap: () => taps.add(key),
                      child: SizedBox(height: 40, child: Text(key)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    await clickWithMouse(tester, find.byKey(const ValueKey('row-a')));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await clickWithMouse(tester, find.byKey(const ValueKey('row-b')));

    expect(taps, ['a', 'b']);
  });

  testWidgets('a press in a row\'s margin focuses the list there', (
    tester,
  ) async {
    // Card rows sit inside a margin that keeps neighbouring cards apart. A
    // press there still belongs to the row: the list takes focus and the
    // arrows carry on from it.
    final log = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KeyboardListNavigator(
            keys: const ['a', 'b', 'c'],
            currentKey: null,
            onMove: (key) => log.add('move:$key'),
            child: ListView(
              children: [
                for (final key in const ['a', 'b', 'c'])
                  KeyboardListItem(
                    navigationKey: key,
                    child: Padding(
                      key: ValueKey('row-$key'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: InkWell(
                        onTap: () {},
                        child: SizedBox(height: 40, child: Text(key)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tapAt(
      tester.getTopLeft(find.byKey(const ValueKey('row-b'))) +
          const Offset(4, 2),
    );
    await tester.pumpAndSettle();
    expect(_primary?.debugLabel, KeyboardListNavigator.focusDebugLabel);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(log, ['move:c']);
  });

  testWidgets('a click moves the cursor the arrows continue from', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b', 'c', 'd'], log: log));
    await _focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    // Clicking two rows away from the keyboard position, then pressing Down,
    // continues from the clicked row (#3065).
    await tester.tap(find.byKey(const ValueKey('row-c')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'move:d']);
  });

  testWidgets('a click moves the cursor even when it selects nothing', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(
      _Host(keys: const ['a', 'b', 'c', 'd'], log: log, tapSelects: false),
    );

    await tester.tap(find.byKey(const ValueKey('row-b')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(log, ['move:c']);
  });

  testWidgets('a selection lagging behind fast moves does not pull back', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(
      _Host(
        keys: const ['a', 'b', 'c', 'd', 'e'],
        initial: 'a',
        log: log,
        moveLag: const Duration(milliseconds: 20),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('row-a')));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    // The first move's selection lands now, the second's not yet.
    await tester.pump(const Duration(milliseconds: 15));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'move:c', 'move:d']);
  });

  testWidgets('a later outside selection of a key moved over is honoured', (
    tester,
  ) async {
    final log = <String>[];
    final host = GlobalKey<_HostState>();
    await tester.pumpWidget(
      _Host(
        key: host,
        keys: const ['a', 'b', 'c', 'd'],
        log: log,
        echoMoves: false,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('row-a')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    // Opened from elsewhere, long after the keyboard passed over it.
    host.currentState!.select('b');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'move:c', 'move:c']);
  });

  testWidgets('an unbuilt row is reached even when rows vary in height', (
    tester,
  ) async {
    final keys = [for (var i = 0; i < 200; i++) 'k$i'];
    final host = GlobalKey<_HostState>();
    // Tall rows first, short ones after: a jump in proportion to the row's
    // index lands far short of where the row really is.
    await tester.pumpWidget(
      _Host(
        key: host,
        keys: keys,
        rowHeight: (index) => index < 100 ? 400 : 10,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    // Settle at the bottom first, where the extent is fully known.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-k199')).hitTestable(), findsOne);

    host.currentState!.select('k20');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('row-k21')).hitTestable(), findsOne);
  });

  testWidgets('the ends of the list hold the cursor and keep focus', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b'], log: log));
    await _focusList(tester);
    final listFocus = _primary;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    expect(log, isEmpty);
    expect(_primary, same(listFocus));
  });

  testWidgets('with no current key, Down starts at the top, Up at the bottom', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b', 'c'], log: log));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    expect(log, ['move:c']);
  });

  testWidgets('Enter activates the cursor', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b'], log: log));
    await _focusList(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'activate:b']);
  });

  testWidgets('Left and Right do nothing without handlers, focus stays put', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b'], log: log));
    await _focusList(tester);
    final listFocus = _primary;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();

    expect(log, isEmpty);
    expect(_primary, same(listFocus));
  });

  testWidgets('Right expands, Left collapses and moves to the returned key', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(
      _Host(
        keys: const ['group', 'a', 'b'],
        initial: 'a',
        log: log,
        onExpand: (key) => log.add('expand:$key'),
        onCollapse: (key) {
          log.add('collapse:$key');
          return 'group';
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('row-a')));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    expect(log, ['collapse:a', 'move:group', 'expand:group']);
  });

  testWidgets('the list is a single Tab stop', (tester) async {
    await tester.pumpWidget(const _Host(keys: ['a', 'b', 'c']));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedHolds('before'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      _primary?.debugLabel,
      KeyboardListNavigator.focusDebugLabel,
      reason: 'the second Tab enters the list as a whole',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      _focusedHolds('after'),
      findsOneWidget,
      reason: 'the third Tab leaves the list rather than walking its rows',
    );
  });

  group('the keyboard cursor draws no ring around its row (#3438)', () {
    // Desktop highlighting, where the ring used to show: a clicked or
    // keyboard-reached row is marked by its list's own highlight fill alone.
    testWidgets('a mouse click leaves the clicked row plain', (tester) async {
      useDesktopFocusHighlighting();
      await tester.pumpWidget(const _Host(keys: ['a', 'b', 'c']));

      await clickWithMouse(tester, find.byKey(const ValueKey('row-b')));

      expect(_primary?.debugLabel, KeyboardListNavigator.focusDebugLabel);
      expect(_row('b'), _paintsNoOutline);
    });

    testWidgets('an arrow after a click leaves the cursor row plain', (
      tester,
    ) async {
      useDesktopFocusHighlighting();
      await tester.pumpWidget(const _Host(keys: ['a', 'b', 'c']));
      await clickWithMouse(tester, find.byKey(const ValueKey('row-a')));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(_row('b'), _paintsNoOutline);
    });

    testWidgets('Tab into the list leaves the current row plain', (
      tester,
    ) async {
      useDesktopFocusHighlighting();
      await tester.pumpWidget(const _Host(keys: ['a', 'b', 'c'], initial: 'b'));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      expect(_primary?.debugLabel, KeyboardListNavigator.focusDebugLabel);
      expect(_row('b'), _paintsNoOutline);
    });
  });

  testWidgets('modified arrows are left to other handlers', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b'], log: log));
    await _focusList(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    expect(log, isEmpty);
  });

  testWidgets('a held arrow keeps moving', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: const ['a', 'b', 'c'], log: log));
    await _focusList(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(log, ['move:b', 'move:c']);
  });

  testWidgets('a move scrolls an off-screen row into view', (tester) async {
    final keys = [for (var i = 0; i < 60; i++) 'k$i'];
    await tester.pumpWidget(_Host(keys: keys, initial: 'k0'));
    await tester.tap(find.byKey(const ValueKey('row-k0')));
    await tester.pumpAndSettle();

    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('row-k30')).hitTestable(), findsOneWidget);
  });

  testWidgets('a jump to a row that was never built still reveals it', (
    tester,
  ) async {
    final keys = [for (var i = 0; i < 200; i++) 'k$i'];
    final log = <String>[];
    await tester.pumpWidget(_Host(keys: keys, log: log));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    // Nothing is current, so Up goes to the far end of a long list.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    expect(log, ['move:k199']);
    expect(
      find.byKey(const ValueKey('row-k199')).hitTestable(),
      findsOneWidget,
    );
  });

  group('focusRow (#5869)', () {
    testWidgets('focuses the list with the cursor on the row', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(_Host(keys: const ['a', 'b', 'c'], log: log));
      await tester.tap(find.text('before'));
      await tester.pump();

      KeyboardListNavigator.focusRow(tester.element(find.text('a')), 'b');
      await tester.pump();
      expect(_primary?.debugLabel, KeyboardListNavigator.focusDebugLabel);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(log, ['move:c']);
    });
  });

  group('revealRow', () {
    testWidgets('brings an unbuilt row to the top without moving the cursor', (
      tester,
    ) async {
      final keys = [for (var i = 0; i < 300; i++) 'row$i'];
      late BuildContext inside;
      String? moved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KeyboardListNavigator(
              keys: keys,
              currentKey: null,
              onMove: (key) => moved = key,
              onActivate: (_) {},
              child: Builder(
                builder: (context) {
                  inside = context;
                  return ListView.builder(
                    itemCount: keys.length,
                    itemBuilder: (_, i) => KeyboardListItem(
                      navigationKey: keys[i],
                      child: SizedBox(
                        height: 40 + (i % 3) * 10.0,
                        child: Text(keys[i]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      KeyboardListNavigator.revealRow(inside, 'row250');
      await tester.pumpAndSettle();

      expect(find.text('row250'), findsOneWidget);
      final listTop = tester.getTopLeft(find.byType(ListView)).dy;
      expect(tester.getTopLeft(find.text('row250')).dy, closeTo(listTop, 1));
      expect(moved, isNull);
    });
  });

  group('keepRowVisible', () {
    final keys = [for (var i = 0; i < 300; i++) 'row$i'];
    late BuildContext inside;
    late ScrollController controller;
    String? moved;

    Future<void> pumpList(WidgetTester tester) async {
      controller = ScrollController();
      addTearDown(controller.dispose);
      moved = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KeyboardListNavigator(
              keys: keys,
              currentKey: null,
              onMove: (key) => moved = key,
              onActivate: (_) {},
              child: Builder(
                builder: (context) {
                  inside = context;
                  return ListView.builder(
                    controller: controller,
                    itemCount: keys.length,
                    itemExtent: 50,
                    itemBuilder: (_, i) => KeyboardListItem(
                      navigationKey: keys[i],
                      child: Text(keys[i]),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    Rect list(WidgetTester tester) => tester.getRect(find.byType(ListView));
    Rect row(WidgetTester tester, String key) => tester.getRect(
      find.ancestor(
        of: find.text(key),
        matching: find.byType(KeyboardListItem),
      ),
    );

    testWidgets('leaves a row in full view where it is', (tester) async {
      await pumpList(tester);
      controller.jumpTo(1000);
      await tester.pump();

      KeyboardListNavigator.keepRowVisible(inside, 'row25');
      await tester.pumpAndSettle();

      expect(controller.offset, 1000);
      expect(moved, isNull);
    });

    testWidgets('scrolls a row cut off at the bottom just into view', (
      tester,
    ) async {
      await pumpList(tester);
      final rows = (list(tester).height / 50).floor();
      controller.jumpTo(1025);
      await tester.pump();
      final key = 'row${20 + rows}';
      expect(row(tester, key).bottom, greaterThan(list(tester).bottom));

      KeyboardListNavigator.keepRowVisible(inside, key);
      await tester.pumpAndSettle();

      expect(row(tester, key).bottom, closeTo(list(tester).bottom, 0.5));
      expect(moved, isNull);
    });

    testWidgets('builds an off-screen row and shows it whole', (tester) async {
      await pumpList(tester);

      KeyboardListNavigator.keepRowVisible(inside, 'row250');
      await tester.pumpAndSettle();

      final shown = row(tester, 'row250');
      expect(shown.top, greaterThanOrEqualTo(list(tester).top - 0.5));
      expect(shown.bottom, lessThanOrEqualTo(list(tester).bottom + 0.5));
      expect(moved, isNull);
    });
  });
}
