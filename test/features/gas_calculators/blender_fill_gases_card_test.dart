import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/gas_calculators/domain/blending/blender_gas_role.dart';
import 'package:submersion/features/gas_calculators/domain/blending/flush_fee.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/blender_settings_page.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../support/fake_app_settings_repository.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier(super.settings);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// The Riverpod `Override` type is sealed and not re-exported, so overrides
// are threaded through as `dynamic` and cast at the `ProviderScope` boundary
// (see test/helpers/test_app.dart).
Future<WidgetRef> _pump(
  WidgetTester tester, {
  List<dynamic> overrides = const [],
}) async {
  late WidgetRef captured;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => _TestSettingsNotifier(const AppSettings()),
        ),
        ...overrides,
      ].cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return const BlenderSettingsPage();
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return captured;
}

void main() {
  late String? previousLocale;

  setUp(() => previousLocale = Intl.defaultLocale);

  tearDown(() => Intl.defaultLocale = previousLocale);

  testWidgets('rows are labelled by role, not by bank number', (tester) async {
    // Issue #42: banks are identities (oxygen, helium, topup) rather than
    // positions, and the defaults fill oxygen, then helium, then topup.
    await _pump(tester);

    expect(find.text('O₂'), findsOneWidget);
    expect(find.text('Helium'), findsOneWidget);
    expect(find.text('Topup'), findsOneWidget);
    expect(find.text('1.'), findsNothing);
  });

  testWidgets('the oxygen and helium roles show no purity field at all', (
    tester,
  ) async {
    // Issue #42: only the topup role's oxygen fraction is editable; oxygen
    // and helium are always 100% pure. Issue #44 follow-up: that fixed
    // value is no longer shown at all, not even as read-only text -- a
    // number nobody can change isn't information the diver needs here.
    await _pump(tester);

    expect(find.text('100 %'), findsNothing);
    expect(find.byKey(const Key('blender-gas-fixed-o2')), findsNothing);
    expect(find.byKey(const Key('blender-gas-fixed-he')), findsNothing);
    // Only the topup role gets a mix field.
    expect(find.byKey(const Key('blender-topup-o2')), findsOneWidget);
  });

  testWidgets('an unreadable topup O2 shows the error and keeps the stored '
      'fraction (#1900)', (tester) async {
    final ref = await _pump(tester);

    await tester.enterText(find.byKey(const Key('blender-topup-o2')), '32');
    await tester.pump();
    await tester.enterText(find.byKey(const Key('blender-topup-o2')), ',');
    await tester.pump();

    final field = tester.widget<TextField>(
      find.byKey(const Key('blender-topup-o2')),
    );
    expect(field.decoration?.errorText, isNotNull);
    expect(
      ref.read(blenderTopupO2PercentProvider),
      closeTo(32, 0.001),
      reason: 'unreadable text used to read as 0 % O2',
    );
  });

  testWidgets('submitting the topup O2 field saves the preferences', (
    tester,
  ) async {
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );

    await tester.enterText(find.byKey(const Key('blender-topup-o2')), '32');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(ref.read(blenderTopupO2PercentProvider), closeTo(32, 0.001));
    expect(repo.blenderPreferences?.topupO2Percent, closeTo(32, 0.001));
  });

  testWidgets('a stored price seeds its role row field, converted for '
      'display', (tester) async {
    // Eric's PR #1359 review point 3: the price sits directly below its
    // own fill-gas row, keyed by role (issue #42) so it survives a reorder.
    await _pump(
      tester,
      overrides: [
        blenderGasPricesProvider.overrideWith(
          (ref) => const [12.5, null, null],
        ),
      ],
    );

    expect(find.widgetWithText(TextField, '12.5'), findsOneWidget);
  });

  testWidgets('submitting a role row price field saves the preferences', (
    tester,
  ) async {
    final repo = FakeAppSettingsRepository();
    await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );

    await tester.enterText(
      find.byKey(const Key('blender-gas-price-o2')),
      '9.5',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      repo.blenderPreferences?.gasPrices[BlenderGasRole.o2.index],
      closeTo(9.5, 0.001),
    );
  });

  testWidgets('dragging a row by its handle reorders and saves the fill '
      'order (#5880)', (tester) async {
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );
    expect(ref.read(blenderFillOrderProvider), kDefaultBlenderFillOrder);

    // Oxygen's handle, dragged past the helium row's middle.
    final handle = find.byKey(const Key('blender-gas-drag-o2'));
    final below = tester.getCenter(
      find.byKey(const Key('blender-gas-price-he')),
    );
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(
        Offset(0, (below.dy - tester.getCenter(handle).dy + 40) / 10),
      );
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    const moved = [BlenderGasRole.he, BlenderGasRole.o2, BlenderGasRole.topup];
    expect(ref.read(blenderFillOrderProvider), moved);
    expect(repo.blenderPreferences?.fillOrder, moved);
  });

  testWidgets('a row keeps its height when it moves into or out of the '
      'first slot (#5880)', (tester) async {
    // The list sizes the dragged row's gap from the row as it was. A row
    // whose spacing depended on its slot changed height when it moved, so
    // the rows jumped once a drag ended.
    final ref = await _pump(tester);
    final o2Row = find.byKey(const ValueKey(BlenderGasRole.o2));
    final firstSlotHeight = tester.getSize(o2Row).height;

    ref.read(blenderFillOrderProvider.notifier).state = const [
      BlenderGasRole.he,
      BlenderGasRole.o2,
      BlenderGasRole.topup,
    ];
    await tester.pumpAndSettle();

    expect(tester.getSize(o2Row).height, firstSlotHeight);
  });

  testWidgets('the up/down arrows are gone (#5880)', (tester) async {
    await _pump(tester);

    expect(find.byIcon(Icons.arrow_upward), findsNothing);
    expect(find.byIcon(Icons.arrow_downward), findsNothing);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
  });

  testWidgets('dragging a row elsewhere than its handle does not reorder', (
    tester,
  ) async {
    final ref = await _pump(tester);

    await tester.drag(find.text('O₂'), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(ref.read(blenderFillOrderProvider), kDefaultBlenderFillOrder);
  });

  testWidgets('a screen reader moves a row with the handle\'s actions '
      '(#5880)', (tester) async {
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );

    /// The screen reader actions on the handle of [role], by label.
    Map<String, VoidCallback> actionsOf(String role) => {
      for (final entry
          in tester
              .widget<Semantics>(find.byKey(Key('blender-gas-drag-$role')))
              .properties
              .customSemanticsActions!
              .entries)
        entry.key.label!: entry.value,
    };

    // The first row has no "up", the last no "down".
    expect(actionsOf('o2').keys, ['Move O₂ down']);
    expect(actionsOf('topup').keys, ['Move Topup up']);

    actionsOf('o2')['Move O₂ down']!();
    await tester.pumpAndSettle();
    expect(ref.read(blenderFillOrderProvider), [
      BlenderGasRole.he,
      BlenderGasRole.o2,
      BlenderGasRole.topup,
    ]);

    actionsOf('topup')['Move Topup up']!();
    await tester.pumpAndSettle();
    const moved = [BlenderGasRole.he, BlenderGasRole.topup, BlenderGasRole.o2];
    expect(ref.read(blenderFillOrderProvider), moved);
    expect(repo.blenderPreferences?.fillOrder, moved);
  });

  testWidgets('a focused handle moves its row with Alt+Up and Alt+Down '
      '(#5880)', (tester) async {
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );

    Future<void> focusHandle(String role) async {
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(Key('blender-gas-drag-$role')),
            matching: find.byIcon(Icons.drag_handle),
          ),
        ),
      ).requestFocus();
      await tester.pump();
    }

    Future<void> altPress(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    await focusHandle('o2');
    // The first row has nowhere up to go.
    await altPress(LogicalKeyboardKey.arrowUp);
    expect(ref.read(blenderFillOrderProvider), kDefaultBlenderFillOrder);

    await altPress(LogicalKeyboardKey.arrowDown);
    const moved = [BlenderGasRole.he, BlenderGasRole.o2, BlenderGasRole.topup];
    expect(ref.read(blenderFillOrderProvider), moved);
    expect(repo.blenderPreferences?.fillOrder, moved);

    // The handle keeps focus as its row moves, so a second press goes on.
    await altPress(LogicalKeyboardKey.arrowDown);
    expect(ref.read(blenderFillOrderProvider), [
      BlenderGasRole.he,
      BlenderGasRole.topup,
      BlenderGasRole.o2,
    ]);
  });

  testWidgets('tapping the handle offers the moves as a menu (#5880)', (
    tester,
  ) async {
    // Flutter web does not pass custom screen reader actions to the
    // browser, so the handle is also a plain button that opens its moves.
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );

    await tester.tap(find.byKey(const Key('blender-gas-drag-o2')));
    await tester.pumpAndSettle();

    // The first row has nowhere up to go.
    final up = tester.widget<MenuItemButton>(
      find.widgetWithText(MenuItemButton, 'Move O₂ up'),
    );
    expect(up.onPressed, isNull);

    await tester.tap(find.widgetWithText(MenuItemButton, 'Move O₂ down'));
    await tester.pumpAndSettle();

    const moved = [BlenderGasRole.he, BlenderGasRole.o2, BlenderGasRole.topup];
    expect(ref.read(blenderFillOrderProvider), moved);
    expect(repo.blenderPreferences?.fillOrder, moved);
    expect(find.widgetWithText(MenuItemButton, 'Move O₂ down'), findsNothing);
  });

  testWidgets('the handle reads as a button a screen reader can press '
      '(#5880)', (tester) async {
    // Flutter checks for live handles before tear-down runs, so this one is
    // disposed in the body.
    final semantics = tester.ensureSemantics();
    await _pump(tester);

    expect(
      tester.getSemantics(find.byKey(const Key('blender-gas-drag-he'))),
      isSemantics(label: 'Helium', isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('Enter on a focused handle opens its menu with focus inside, '
      'so the keyboard can pick a move (#5880)', (tester) async {
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );
    Focus.of(
      tester.element(
        find.descendant(
          of: find.byKey(const Key('blender-gas-drag-he')),
          matching: find.byIcon(Icons.drag_handle),
        ),
      ),
    ).requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(MenuItemButton, 'Move Helium up'), findsOne);
    expect(find.widgetWithText(MenuItemButton, 'Move Helium down'), findsOne);
    // Focus left on the handle would go on to the price field below, so
    // the first move holds it, and the arrow keys walk the menu.
    FocusNode focusOf(String text) => Focus.of(tester.element(find.text(text)));
    expect(focusOf('Move Helium up').hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focusOf('Move Helium down').hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    const moved = [BlenderGasRole.o2, BlenderGasRole.topup, BlenderGasRole.he];
    expect(ref.read(blenderFillOrderProvider), moved);
    expect(repo.blenderPreferences?.fillOrder, moved);
  });

  testWidgets('a menu opened on the first row focuses its only move, down '
      '(#5880)', (tester) async {
    await _pump(tester);
    Focus.of(
      tester.element(
        find.descendant(
          of: find.byKey(const Key('blender-gas-drag-o2')),
          matching: find.byIcon(Icons.drag_handle),
        ),
      ),
    ).requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(
      Focus.of(tester.element(find.text('Move O₂ down'))).hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('tabbing onto a handle below the fold scrolls it into view '
      '(#5880)', (tester) async {
    // The rows sit in a viewport of their own inside the page, and focus
    // traversal asks the viewport nearest the focused widget how far to
    // scroll the page.
    tester.view.physicalSize = const Size(800, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);

    final handle = find.descendant(
      of: find.byKey(const Key('blender-gas-drag-topup')),
      matching: find.byIcon(Icons.drag_handle),
    );
    expect(tester.getRect(handle).bottom, greaterThan(260));

    // What Tab does with the next widget in line: focus it, and keep it
    // visible at the bottom of the page.
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
      Focus.of(tester.element(handle)),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pumpAndSettle();

    expect(tester.getRect(handle).bottom, lessThanOrEqualTo(260));
  });

  testWidgets('dragging a row toward the screen edge scrolls the settings '
      'page (#5880)', (tester) async {
    // A short window, so the page has room to scroll.
    tester.view.physicalSize = const Size(800, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);

    final page = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(page.position.pixels, 0);

    final handle = find.byKey(const Key('blender-gas-drag-o2'));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    final start = tester.getCenter(handle);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, (495 - start.dy) / 10));
      await tester.pump();
    }
    // Held at the bottom edge, the list scrolls the page under the row.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(page.position.pixels, greaterThan(0));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a role keeps its own price after being reordered', (
    tester,
  ) async {
    // Issue #42: the price belongs to the role's identity, not to the row
    // position, so moving a role must not move its price to another role.
    final ref = await _pump(
      tester,
      overrides: [
        blenderGasPricesProvider.overrideWith(
          (ref) => const [12.5, null, null],
        ),
      ],
    );

    ref.read(blenderFillOrderProvider.notifier).state = [
      BlenderGasRole.he,
      BlenderGasRole.o2,
      BlenderGasRole.topup,
    ];
    await tester.pumpAndSettle();

    final o2Price = tester.widget<TextField>(
      find.byKey(const Key('blender-gas-price-o2')),
    );
    expect(o2Price.controller?.text, '12.5');
  });

  testWidgets('a stored flush volume seeds its role row field, converted for '
      'display', (tester) async {
    // Issue #42 follow-up: the purge volume moved here from the Cost card,
    // keyed by role so it survives a reorder like the price does.
    await _pump(
      tester,
      overrides: [
        blenderFlushFeeGasesProvider.overrideWith(
          (ref) => const [
            FlushFeeGasSetting(volumeLiters: 40),
            FlushFeeGasSetting(volumeLiters: 20),
            FlushFeeGasSetting(volumeLiters: 20),
          ],
        ),
      ],
    );

    expect(find.widgetWithText(TextField, '40'), findsOneWidget);
  });

  testWidgets('submitting a role row flush volume field saves the '
      'preferences', (tester) async {
    final repo = FakeAppSettingsRepository();
    final ref = await _pump(
      tester,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repo)],
    );

    await tester.enterText(
      find.byKey(const Key('blender-flush-fee-volume-o2')),
      '40',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      ref
          .read(blenderFlushFeeGasesProvider)[BlenderGasRole.o2.index]
          .volumeLiters,
      closeTo(40, 0.001),
    );
    expect(
      repo
          .blenderPreferences
          ?.flushFeeGases[BlenderGasRole.o2.index]
          .volumeLiters,
      closeTo(40, 0.001),
    );
  });

  testWidgets('a role keeps its own flush volume after being reordered', (
    tester,
  ) async {
    // Issue #42 follow-up: same reordering guarantee as the price.
    final ref = await _pump(
      tester,
      overrides: [
        blenderFlushFeeGasesProvider.overrideWith(
          (ref) => const [
            FlushFeeGasSetting(volumeLiters: 40),
            FlushFeeGasSetting(volumeLiters: 20),
            FlushFeeGasSetting(volumeLiters: 20),
          ],
        ),
      ],
    );

    ref.read(blenderFillOrderProvider.notifier).state = [
      BlenderGasRole.he,
      BlenderGasRole.o2,
      BlenderGasRole.topup,
    ];
    await tester.pumpAndSettle();

    final o2Volume = tester.widget<TextField>(
      find.byKey(const Key('blender-flush-fee-volume-o2')),
    );
    expect(o2Volume.controller?.text, '40');
  });

  testWidgets('a dot under a German locale is auto-corrected to the price it '
      'unambiguously means, with no error', (tester) async {
    // Under de, '.' is the grouping separator, not the decimal one, but
    // "12.5" cannot be a well-formed grouping either way (a group of one
    // digit), so it unambiguously means 12,5 -- smartParseUserDecimal
    // corrects it rather than discarding it (#1091's original fix stays
    // intact for the genuinely ambiguous shapes).
    Intl.defaultLocale = 'de';
    final ref = await _pump(
      tester,
      overrides: [
        blenderGasPricesProvider.overrideWith((ref) => const [9.5, null, null]),
      ],
    );

    await tester.enterText(
      find.byKey(const Key('blender-gas-price-o2')),
      '12.5',
    );
    await tester.pump();

    final field = tester.widget<TextField>(
      find.byKey(const Key('blender-gas-price-o2')),
    );
    expect(field.decoration?.errorText, isNull);
    expect(
      ref.read(blenderGasPricesProvider)[BlenderGasRole.o2.index],
      closeTo(12.5, 0.001),
    );
  });

  testWidgets(
    'a dot under a German locale is auto-corrected on the flush volume '
    'field too',
    (tester) async {
      Intl.defaultLocale = 'de';
      final ref = await _pump(tester);

      await tester.enterText(
        find.byKey(const Key('blender-flush-fee-volume-o2')),
        '12.5',
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const Key('blender-flush-fee-volume-o2')),
      );
      expect(field.decoration?.errorText, isNull);
      expect(
        ref
            .read(blenderFlushFeeGasesProvider)[BlenderGasRole.o2.index]
            .volumeLiters,
        closeTo(12.5, 0.001),
      );
    },
  );

  testWidgets('a valid comma decimal under a German locale clears the error', (
    tester,
  ) async {
    Intl.defaultLocale = 'de';
    await _pump(tester);

    await tester.enterText(
      find.byKey(const Key('blender-gas-price-o2')),
      '12,5',
    );
    await tester.pump();

    final field = tester.widget<TextField>(
      find.byKey(const Key('blender-gas-price-o2')),
    );
    expect(field.decoration?.errorText, isNull);
  });

  testWidgets(
    'a genuinely unreadable price shows the error and keeps the price '
    'that was already stored',
    (tester) async {
      // A lone separator has nothing on either side for
      // smartParseUserDecimal to correct, unlike the single-dot-under-German
      // case above -- genuinely unreadable under any locale. The stored
      // price must survive the bad keystroke rather than being discarded
      // (see _priceOrKeep/#1876 hardening).
      final ref = await _pump(
        tester,
        overrides: [
          blenderGasPricesProvider.overrideWith(
            (ref) => const [9.5, null, null],
          ),
        ],
      );

      await tester.enterText(
        find.byKey(const Key('blender-gas-price-o2')),
        ',',
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const Key('blender-gas-price-o2')),
      );
      expect(field.decoration?.errorText, isNotNull);
      expect(
        ref.read(blenderGasPricesProvider)[BlenderGasRole.o2.index],
        closeTo(9.5, 0.001),
      );
    },
  );

  testWidgets(
    'a genuinely unreadable flush volume shows the error and keeps the '
    'volume that was already stored',
    (tester) async {
      final ref = await _pump(
        tester,
        overrides: [
          blenderFlushFeeGasesProvider.overrideWith(
            (ref) => const [
              FlushFeeGasSetting(volumeLiters: 40),
              FlushFeeGasSetting(volumeLiters: 20),
              FlushFeeGasSetting(volumeLiters: 20),
            ],
          ),
        ],
      );

      await tester.enterText(
        find.byKey(const Key('blender-flush-fee-volume-o2')),
        ',',
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const Key('blender-flush-fee-volume-o2')),
      );
      expect(field.decoration?.errorText, isNotNull);
      expect(
        ref
            .read(blenderFlushFeeGasesProvider)[BlenderGasRole.o2.index]
            .volumeLiters,
        closeTo(40, 0.001),
      );
    },
  );
}
