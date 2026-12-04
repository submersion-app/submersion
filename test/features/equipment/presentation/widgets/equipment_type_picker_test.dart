import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_groups.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_picker.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_app.dart';

/// The grouped, searchable equipment type picker (#5248).
void main() {
  void setWidth(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder row(EquipmentType type) =>
      find.byKey(ValueKey('equipment-type-picker-${type.name}'));
  final search = find.byKey(const ValueKey('equipment-type-picker-search'));

  /// Scrolls [finder] into view and taps it.
  Future<void> tapRow(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Pumps a button that opens the single picker and records its answer.
  Future<List<EquipmentTypeChoice?>> openSingle(
    WidgetTester tester, {
    EquipmentType? selected,
    String? noneLabel,
    ValueChanged<String>? onSuggest,
    Locale locale = const Locale('en'),
  }) async {
    final answers = <EquipmentTypeChoice?>[];
    await tester.pumpWidget(
      testApp(
        locale: locale,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await showEquipmentTypePicker(
                context,
                title: 'Type',
                selected: selected,
                noneLabel: noneLabel,
                onSuggest: onSuggest,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  group('single picker', () {
    testWidgets('a phone gets a sheet without focus on the search', (
      tester,
    ) async {
      setWidth(tester, 400);
      await openSingle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      final field = tester.widget<TextField>(search);
      expect(field.autofocus, isFalse);
    });

    testWidgets('a desktop gets a dialog with focus on the search', (
      tester,
    ) async {
      setWidth(tester, 1200);
      await openSingle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      final field = tester.widget<TextField>(search);
      expect(field.autofocus, isTrue);
    });

    testWidgets('browsing shows the groups with their types', (tester) async {
      setWidth(tester, 1200);
      await openSingle(tester);
      expect(find.text('Life support'), findsOneWidget);
      expect(find.text('Instruments'), findsOneWidget);
      // Within a group, alphabetical: Compass before Dive Computer.
      final compass = tester.getTopLeft(row(EquipmentType.compass)).dy;
      final computer = tester.getTopLeft(row(EquipmentType.computer)).dy;
      final heading = tester.getTopLeft(find.text('Instruments')).dy;
      expect(heading, lessThan(compass));
      expect(compass, lessThan(computer));
    });

    testWidgets('tapping a type returns it', (tester) async {
      setWidth(tester, 1200);
      final answers = await openSingle(tester);
      await tapRow(tester, row(EquipmentType.compass));
      expect(answers.single?.type, EquipmentType.compass);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('the selected type is marked and scrolled into view', (
      tester,
    ) async {
      setWidth(tester, 1200);
      await openSingle(tester, selected: EquipmentType.battery);
      final tile = tester.widget<ListTile>(row(EquipmentType.battery));
      expect(tile.selected, isTrue);
      expect(row(EquipmentType.battery).hitTestable(), findsOneWidget);
    });

    testWidgets('searching lists matches with their group', (tester) async {
      setWidth(tester, 1200);
      await openSingle(tester);
      await tester.enterText(search, 'spg');
      await tester.pumpAndSettle();
      expect(row(EquipmentType.instrument), findsOneWidget);
      expect(row(EquipmentType.compass), findsNothing);
      expect(
        find.descendant(
          of: row(EquipmentType.instrument),
          matching: find.text('Instruments'),
        ),
        findsOneWidget,
      );
      // Headings give way to the group under each match.
      expect(find.text('Life support'), findsNothing);
    });

    testWidgets('Enter picks the first match', (tester) async {
      setWidth(tester, 1200);
      final answers = await openSingle(tester);
      await tester.enterText(search, 'scooter');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(answers.single?.type, EquipmentType.dpv);
    });

    testWidgets('no match offers the suggest link', (tester) async {
      setWidth(tester, 1200);
      final suggested = <String>[];
      final answers = await openSingle(tester, onSuggest: suggested.add);
      await tester.enterText(search, ' xyzzy ');
      await tester.pumpAndSettle();
      expect(find.text('No type matches'), findsOneWidget);
      await tester.tap(find.text("Can't find a fit? Suggest a category"));
      await tester.pumpAndSettle();
      // The search text starts the suggestion.
      expect(suggested, ['xyzzy']);
      expect(answers.single, isNull);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('no match without a suggest action shows no link', (
      tester,
    ) async {
      setWidth(tester, 1200);
      await openSingle(tester);
      await tester.enterText(search, 'xyzzy');
      await tester.pumpAndSettle();
      expect(find.text('No type matches'), findsOneWidget);
      expect(find.text("Can't find a fit? Suggest a category"), findsNothing);
    });

    testWidgets('the none entry returns a choice without a type', (
      tester,
    ) async {
      setWidth(tester, 1200);
      final answers = await openSingle(
        tester,
        selected: EquipmentType.mask,
        noneLabel: 'None',
      );
      await tapRow(
        tester,
        find.byKey(const ValueKey('equipment-type-picker-none')),
      );
      expect(answers.single, isNotNull);
      expect(answers.single!.type, isNull);
    });

    for (final tag in const ['de', 'fr']) {
      testWidgets('each group is alphabetical by its $tag labels', (
        tester,
      ) async {
        setWidth(tester, 1200);
        await openSingle(tester, locale: Locale(tag));
        final l10n = lookupAppLocalizations(Locale(tag));
        for (final group in EquipmentTypeGroup.values) {
          final types = typesInGroup(group);
          final shown = [...types]
            ..sort(
              (a, b) => tester
                  .getTopLeft(row(a))
                  .dy
                  .compareTo(tester.getTopLeft(row(b)).dy),
            );
          expect(
            [for (final t in shown) t.localizedName(l10n)],
            [
              for (final t in types.sortedByLocalizedName(l10n))
                t.localizedName(l10n),
            ],
            reason: group.name,
          );
        }
      });
    }

    testWidgets('Cancel returns nothing', (tester) async {
      setWidth(tester, 400);
      final answers = await openSingle(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answers.single, isNull);
    });
  });

  group('multi picker', () {
    Future<List<Set<EquipmentType>?>> openMulti(
      WidgetTester tester,
      Set<EquipmentType> selected, {
      ValueChanged<String>? onSuggest,
    }) async {
      final answers = <Set<EquipmentType>?>[];
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await showEquipmentTypesPicker(
                  context,
                  title: 'Applies to',
                  selected: selected,
                  onSuggest: onSuggest,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return answers;
    }

    testWidgets('toggles survive a search and Done returns them', (
      tester,
    ) async {
      setWidth(tester, 1200);
      final answers = await openMulti(tester, {EquipmentType.regulator});
      await tester.enterText(search, 'reel');
      await tester.pumpAndSettle();
      await tester.tap(row(EquipmentType.reel));
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      await tapRow(tester, row(EquipmentType.regulator));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(answers.single, {EquipmentType.reel});
    });

    testWidgets('Suggest a category keeps the ticks made so far', (
      tester,
    ) async {
      setWidth(tester, 1200);
      final suggested = <String>[];
      final answers = await openMulti(tester, {
        EquipmentType.regulator,
      }, onSuggest: suggested.add);
      await tester.enterText(search, 'reel');
      await tester.pumpAndSettle();
      await tester.tap(row(EquipmentType.reel));
      await tester.enterText(search, 'xyzzy');
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('equipment-type-picker-suggest')),
      );
      await tester.pumpAndSettle();
      expect(answers.single, {EquipmentType.regulator, EquipmentType.reel});
      expect(suggested, ['xyzzy']);
    });

    testWidgets('Cancel keeps the old selection', (tester) async {
      setWidth(tester, 400);
      final answers = await openMulti(tester, {EquipmentType.regulator});
      await tester.tap(row(EquipmentType.regulator));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answers.single, isNull);
    });
  });

  group('fields', () {
    testWidgets('EquipmentTypeField shows the type and picks a new one', (
      tester,
    ) async {
      setWidth(tester, 1200);
      EquipmentType? picked;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: EquipmentTypeField(
            key: const ValueKey('field'),
            label: 'Type',
            value: EquipmentType.tank,
            onChanged: (t) => picked = t,
          ),
        ),
      );
      expect(find.text('Cylinder'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pumpAndSettle();
      await tapRow(tester, row(EquipmentType.mask));
      expect(picked, EquipmentType.mask);
    });

    testWidgets('the picker title drops a required field\'s asterisk', (
      tester,
    ) async {
      setWidth(tester, 1200);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: EquipmentTypeField(
            key: const ValueKey('field'),
            label: 'Type *',
            value: EquipmentType.tank,
            onChanged: (_) {},
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Type')),
        findsOneWidget,
      );
    });

    testWidgets('a field disabled while its picker is open ignores the pick', (
      tester,
    ) async {
      setWidth(tester, 1200);
      final enabled = ValueNotifier(true);
      addTearDown(enabled.dispose);
      final picked = <EquipmentType?>[];
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: ValueListenableBuilder<bool>(
            valueListenable: enabled,
            builder: (context, on, _) => EquipmentTypeField(
              key: const ValueKey('field'),
              label: 'Type',
              value: EquipmentType.tank,
              onChanged: on ? picked.add : null,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pumpAndSettle();
      // A type lock or an unchecked host arrives while the picker is open.
      enabled.value = false;
      await tester.pump();
      await tapRow(tester, row(EquipmentType.mask));
      expect(picked, isEmpty);
    });

    testWidgets('a disabled EquipmentTypeField does not open', (tester) async {
      setWidth(tester, 1200);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: const EquipmentTypeField(
            key: ValueKey('field'),
            label: 'Type',
            value: EquipmentType.computer,
            helperText: 'locked',
            onChanged: null,
          ),
        ),
      );
      expect(find.text('locked'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('EquipmentTypesField says Any type when empty', (tester) async {
      setWidth(tester, 1200);
      var current = <EquipmentType>{EquipmentType.reel};
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: StatefulBuilder(
            builder: (context, setState) => EquipmentTypesField(
              label: 'Applies to',
              value: current,
              onChanged: (next) => setState(() => current = next),
            ),
          ),
        ),
      );
      expect(find.text('Reel'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(current, isEmpty);
      expect(find.text('Any type'), findsOneWidget);
    });
  });
}
