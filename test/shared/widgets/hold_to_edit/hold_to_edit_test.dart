import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';

import '../../../support/haptics_recorder.dart';

void main() {
  late int edits;
  late int taps;
  setUp(() {
    edits = 0;
    taps = 0;
  });

  /// [holdSetting] is the diver's "Hold to edit" setting; null leaves the
  /// scope out, as a widget pumped on its own has none.
  Widget host({bool canEdit = true, bool? holdSetting = true}) {
    final app = MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ListView(
          children: [
            HoldToEdit(
              onEdit: canEdit ? () => edits++ : null,
              child: ListTile(title: const Text('Row'), onTap: () => taps++),
            ),
          ],
        ),
      ),
    );
    return withHaptics(
      holdSetting == null
          ? app
          : HoldToEditScope(enabled: holdSetting, child: app),
    );
  }

  Finder row() => find.text('Row');

  testWidgets('a full hold opens the editor once, with a charging ramp', (
    tester,
  ) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(host());

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byKey(HoldToEdit.ringKey), findsOneWidget);

    await tester.pump(HoldToEdit.fillTime);
    await tester.pump();
    expect(edits, 1);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);

    await finger.up();
    await tester.pumpAndSettle();
    expect(edits, 1, reason: 'releasing after it opened adds nothing');
    expect(taps, 0, reason: 'a hold is not a tap');
    expect(recorded.first, Haptic.selection);
    expect(recorded.last, Haptic.vibrate);
  });

  testWidgets('letting go early cancels: no editor, no tap', (tester) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(host());

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(HoldToEdit.fillTime ~/ 2);
    await finger.up();
    await tester.pumpAndSettle();

    expect(edits, 0);
    expect(taps, 0);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    expect(recorded, isNot(contains(Haptic.vibrate)));
  });

  testWidgets(
    'with animations turned off, the ring still takes its full time',
    (tester) async {
      // Flutter runs a normal controller at 5 % of its time while the platform
      // disables animations: the hold must not turn into a short touch.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(host());

      final finger = await tester.startGesture(tester.getCenter(row()));
      await tester.pump(HoldToEdit.holdDelay);
      await tester.pump(HoldToEdit.fillTime ~/ 2);
      expect(edits, 0, reason: 'half the fill time is not a full hold');

      await tester.pump(HoldToEdit.fillTime ~/ 2);
      await tester.pump();
      expect(edits, 1);
      await finger.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a quick tap still taps', (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(row());
    await tester.pumpAndSettle();

    expect(taps, 1);
    expect(edits, 0);
  });

  testWidgets('moving the finger away cancels the hold', (tester) async {
    await tester.pumpWidget(host());

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 100));
    await finger.moveBy(const Offset(40, 0));
    await tester.pump(HoldToEdit.fillTime);
    await finger.up();
    await tester.pumpAndSettle();

    expect(edits, 0);
  });

  testWidgets('a second hold after a cancel charges again', (tester) async {
    await tester.pumpWidget(host());

    var finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up();
    await tester.pumpAndSettle();

    finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(HoldToEdit.fillTime);
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();

    expect(edits, 1);
  });

  testWidgets('a mouse hold does nothing but click', (tester) async {
    await tester.pumpWidget(host());

    final mouse = await tester.startGesture(
      tester.getCenter(row()),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(HoldToEdit.holdDelay + HoldToEdit.fillTime);
    await mouse.up();
    await tester.pumpAndSettle();

    expect(edits, 0);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
  });

  testWidgets('without onEdit the row is left as it is', (tester) async {
    await tester.pumpWidget(host(canEdit: false));

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay + HoldToEdit.fillTime);
    await finger.up();
    await tester.pumpAndSettle();

    expect(edits, 0);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    expect(taps, 1, reason: 'a held row taps on release, as before');
  });

  testWidgets('the ring sits under the finger in a zoomed app', (tester) async {
    // The display size setting scales the whole app (DisplayZoomScope), so
    // the overlay's coordinates are not the screen's.
    await tester.pumpWidget(
      Transform.scale(scale: 1.25, alignment: Alignment.topLeft, child: host()),
    );

    final at = tester.getCenter(row());
    final finger = await tester.startGesture(at);
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 200));

    final ring = tester.getCenter(find.byKey(HoldToEdit.ringKey));
    expect((ring - at).distance, lessThan(1));

    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('losing the editor mid-hold drops the charge silently', (
    tester,
  ) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(host());

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 200));
    // Multi-select turns on while the finger still holds.
    await tester.pumpWidget(host(canEdit: false));
    await tester.pump(HoldToEdit.fillTime);
    await finger.up();
    await tester.pumpAndSettle();

    expect(edits, 0);
    expect(recorded, isNot(contains(Haptic.vibrate)));
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
  });

  testWidgets('a row rebuilt for another record mid-hold opens the first', (
    tester,
  ) async {
    final opened = <String>[];
    Widget rowFor(String id) => HoldToEditScope(
      enabled: true,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HoldToEdit(
            onEdit: () => opened.add(id),
            child: const ListTile(title: Text('Row')),
          ),
        ),
      ),
    );
    await tester.pumpWidget(rowFor('a'));

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 200));
    // A sync puts another record in this slot while the finger holds.
    await tester.pumpWidget(rowFor('b'));
    await tester.pump(HoldToEdit.fillTime);
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();

    expect(opened, ['a']);
  });

  testWidgets('switching the editor off and on keeps the row itself', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final before = tester.element(find.byType(ListTile));

    await tester.pumpWidget(host(canEdit: false));
    await tester.pumpWidget(host());

    expect(tester.element(find.byType(ListTile)), same(before));
  });

  testWidgets('a long press of the child wins over a later hold', (
    tester,
  ) async {
    var childHeld = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HoldToEdit(
            delay: HoldToEdit.cardHoldDelay,
            onEdit: () => edits++,
            child: GestureDetector(
              onLongPress: () => childHeld++,
              child: const SizedBox(width: 200, height: 80, child: Text('Row')),
            ),
          ),
        ),
      ),
    );

    final finger = await tester.startGesture(tester.getCenter(row()));
    await tester.pump(HoldToEdit.cardHoldDelay + HoldToEdit.fillTime);
    await finger.up();
    await tester.pumpAndSettle();

    // The child's own 500 ms long press came first: a copyable row keeps
    // copying inside a held card.
    expect(childHeld, 1);
    expect(edits, 0);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
  });

  testWidgets('screen readers get an Edit action instead of the hold', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host());

    final node = tester.getSemantics(row());
    final actions = node.getSemanticsData().customSemanticsActionIds ?? [];
    final labels = [
      for (final id in actions) CustomSemanticsAction.getAction(id)?.label,
    ];
    expect(labels, contains('Edit'));
    // The Edit action stands in for the hold: no long press to trigger it.
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isFalse,
    );

    semantics.dispose();
  });

  testWidgets("a card's Edit action is its own, and its rows read alone", (
    tester,
  ) async {
    // Disposed in finally: the end-of-test handle check runs before any
    // addTearDown callback.
    final semantics = tester.ensureSemantics();
    Widget cards({String? label}) => HoldToEditScope(
      enabled: true,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [
              HoldToEdit(
                onEdit: () => edits++,
                cardLabel: label,
                child: const Column(
                  children: [Text('Cozumel'), Text('Mexico')],
                ),
              ),
              HoldToEdit(
                onEdit: () {},
                cardLabel: label == null ? null : 'Other',
                child: const Text('Elsewhere'),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      await tester.pumpWidget(cards(label: 'Location'));
      expect(find.bySemanticsLabel('Cozumel'), findsOneWidget);
      expect(find.bySemanticsLabel('Mexico'), findsOneWidget);
      final node = tester.getSemantics(find.bySemanticsLabel('Location'));
      final ids = node.getSemanticsData().customSemanticsActionIds ?? [];
      final edit = ids.singleWhere(
        (id) => CustomSemanticsAction.getAction(id)?.label == 'Edit',
      );
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: edit,
        ),
      );
      expect(edits, 1, reason: "the action is this card's, not the other's");

      // A list row's default: the labels merge into the node with the action.
      await tester.pumpWidget(cards());
      expect(find.bySemanticsLabel('Cozumel'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  group('the "Hold to edit" setting (off until the diver turns it on)', () {
    Future<void> holdFull(WidgetTester tester) async {
      final finger = await tester.startGesture(tester.getCenter(row()));
      await tester.pump(HoldToEdit.holdDelay);
      await tester.pump(HoldToEdit.fillTime);
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
    }

    testWidgets('turned off, a hold shows no ring and opens nothing', (
      tester,
    ) async {
      final recorded = recordHaptics();
      await tester.pumpWidget(host(holdSetting: false));

      final finger = await tester.startGesture(tester.getCenter(row()));
      await tester.pump(HoldToEdit.holdDelay + HoldToEdit.fillTime);
      expect(find.byKey(HoldToEdit.ringKey), findsNothing);
      await finger.up();
      await tester.pumpAndSettle();

      expect(edits, 0);
      expect(recorded, isNot(contains(Haptic.vibrate)));
      expect(taps, 1, reason: 'a held row taps on release, as without hold');
    });

    testWidgets('without a scope the hold stays off', (tester) async {
      await tester.pumpWidget(host(holdSetting: null));

      await holdFull(tester);

      expect(edits, 0);
    });

    testWidgets('turned off, screen readers get no Edit action', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(holdSetting: false));

      final node = tester.getSemantics(row());
      final actions = node.getSemanticsData().customSemanticsActionIds ?? [];
      final labels = [
        for (final id in actions) CustomSemanticsAction.getAction(id)?.label,
      ];
      expect(labels, isNot(contains('Edit')));

      semantics.dispose();
    });

    testWidgets('turned off mid-hold, the charge drops silently', (
      tester,
    ) async {
      final recorded = recordHaptics();
      await tester.pumpWidget(host());

      final finger = await tester.startGesture(tester.getCenter(row()));
      await tester.pump(HoldToEdit.holdDelay);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpWidget(host(holdSetting: false));
      await tester.pump(HoldToEdit.fillTime);
      await finger.up();
      await tester.pumpAndSettle();

      expect(edits, 0);
      expect(recorded, isNot(contains(Haptic.vibrate)));
      expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    });

    testWidgets('turned on again, the hold works and the row is the same', (
      tester,
    ) async {
      await tester.pumpWidget(host(holdSetting: false));
      final before = tester.element(find.byType(ListTile));

      await tester.pumpWidget(host());
      await holdFull(tester);

      expect(edits, 1);
      expect(tester.element(find.byType(ListTile)), same(before));
    });
  });

  group('a button excluded from the hold', () {
    late int deletes;
    setUp(() => deletes = 0);

    Widget excludedHost() => withHaptics(
      HoldToEditScope(
        enabled: true,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [
                HoldToEdit(
                  onEdit: () => edits++,
                  child: ListTile(
                    title: const Text('Row'),
                    onTap: () => taps++,
                    trailing: HoldToEditExclusion(
                      child: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Delete',
                        onPressed: () => deletes++,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Future<void> holdFull(WidgetTester tester, Finder target) async {
      final finger = await tester.startGesture(tester.getCenter(target));
      await tester.pump(HoldToEdit.holdDelay);
      await tester.pump(HoldToEdit.fillTime);
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
    }

    testWidgets('holding the button opens no editor and shows its tooltip', (
      tester,
    ) async {
      await tester.pumpWidget(excludedHost());

      await holdFull(tester, find.byIcon(Icons.delete_outline));

      expect(edits, 0);
      expect(deletes, 0);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('holding the rest of the row still opens the editor', (
      tester,
    ) async {
      await tester.pumpWidget(excludedHost());

      await holdFull(tester, row());

      expect(edits, 1);
    });

    testWidgets('tapping the button still presses it', (tester) async {
      await tester.pumpWidget(excludedHost());

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();

      expect((deletes, edits, taps), (1, 0, 0));
    });
  });
}
