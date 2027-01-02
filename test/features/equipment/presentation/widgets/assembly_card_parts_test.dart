import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_fold_strip.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_part_row.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The pieces of an assembly's card in the Equipment list (issue #5869): the
/// fold strip under the assembly, and the slim rows its parts take inside
/// the same card.
void main() {
  const cell = EquipmentItem(
    id: 'cell1',
    name: 'Cell 1',
    type: EquipmentType.o2Cell,
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double width = 400,
    List<Diver>? divers,
    String? activeDiverId,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentRollupClockProvider.overrideWith((ref) async => const {}),
          equipmentAssemblyRollupClockProvider.overrideWith(
            (ref) async => const {},
          ),
          equipmentComponentsIndexProvider.overrideWith(
            (ref) async => ComponentsIndex.empty,
          ),
          activeEquipmentProvider.overrideWith((ref) async => [cell]),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          if (divers != null)
            allDiversProvider.overrideWith((ref) async => divers),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => activeDiverId,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(mainAxisSize: MainAxisSize.min, children: [child]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('AssemblyFoldStrip', () {
    const names = ['Head', 'Cell 1', 'Cell 2'];

    testWidgets('folded, it counts the parts and names them', (tester) async {
      var toggles = 0;
      await pump(
        tester,
        AssemblyFoldStrip(
          partNames: names,
          isExpanded: false,
          onToggle: () => toggles++,
        ),
      );
      expect(find.text('3 parts'), findsOneWidget);
      expect(find.text('Head, Cell 1, Cell 2'), findsOneWidget);
      expect(find.byTooltip('Show parts'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);

      await tester.tap(find.byType(AssemblyFoldStrip));
      expect(toggles, 1);
    });

    testWidgets('open, it counts the parts listed below it', (tester) async {
      await pump(
        tester,
        AssemblyFoldStrip(partNames: names, isExpanded: true, onToggle: () {}),
      );
      expect(find.text('3 parts'), findsOneWidget);
      expect(find.text('Head, Cell 1, Cell 2'), findsNothing);
      expect(find.byTooltip('Hide parts'), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
    });

    testWidgets('reads as one button with its fold state', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        AssemblyFoldStrip(partNames: names, isExpanded: false, onToggle: () {}),
      );
      final node = tester.getSemantics(find.byType(AssemblyFoldStrip));
      expect(
        node,
        matchesSemantics(
          isButton: true,
          hasExpandedState: true,
          isExpanded: false,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          label: '3 parts\nHead, Cell 1, Cell 2',
          tooltip: 'Show parts',
        ),
      );
      handle.dispose();
    });

    testWidgets('is a full touch target', (tester) async {
      await pump(
        tester,
        AssemblyFoldStrip(
          partNames: const ['Head'],
          isExpanded: true,
          onToggle: () {},
        ),
      );
      expect(
        tester.getSize(find.byType(InkWell)).height,
        greaterThanOrEqualTo(kMinInteractiveDimension),
      );
    });

    testWidgets('a long rig keeps to two lines of names at phone width', (
      tester,
    ) async {
      final many = [for (var i = 1; i <= 30; i++) 'Oxygen sensor cell $i'];
      await pump(
        tester,
        AssemblyFoldStrip(partNames: many, isExpanded: false, onToggle: () {}),
        width: 360,
      );
      expect(find.text('30 parts'), findsOneWidget);
      final names = tester.widget<Text>(find.textContaining('cell 1,'));
      expect(names.maxLines, 2);
      expect(names.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
    });
  });

  group('AssemblyPartRow', () {
    testWidgets('shows the part with its type and opens it on a tap', (
      tester,
    ) async {
      var taps = 0;
      await pump(
        tester,
        AssemblyPartRow(item: cell, depth: 1, onTap: () => taps++),
      );
      expect(find.text('Cell 1'), findsOneWidget);
      expect(find.text('O2 cell'), findsOneWidget);
      expect(find.byTooltip('Show parts'), findsNothing);

      await tester.tap(find.text('Cell 1'));
      expect(taps, 1);
    });

    testWidgets('shows the detail that tells identical parts apart', (
      tester,
    ) async {
      await pump(
        tester,
        AssemblyPartRow(item: cell, depth: 1, detail: 'S/N 1234', onTap: () {}),
      );
      expect(find.text('Cell 1'), findsOneWidget);
      expect(find.text('S/N 1234'), findsOneWidget);
    });

    testWidgets('marks a part another profile owns', (tester) async {
      final t = DateTime(2026);
      const theirs = EquipmentItem(
        id: 'spare',
        name: 'Spare second stage',
        type: EquipmentType.secondStage,
        diverId: 'buddy',
      );
      await pump(
        tester,
        AssemblyPartRow(item: theirs, depth: 1, onTap: () {}),
        divers: [
          Diver(id: 'me', name: 'Me', createdAt: t, updatedAt: t),
          Diver(id: 'buddy', name: 'Buddy', createdAt: t, updatedAt: t),
        ],
        activeDiverId: 'me',
      );
      expect(
        find.byKey(const ValueKey('equipment-owner-icon-buddy')),
        findsOneWidget,
      );
    });

    testWidgets('is a full touch target', (tester) async {
      await pump(tester, AssemblyPartRow(item: cell, depth: 1, onTap: () {}));
      expect(
        tester.getSize(find.byType(AssemblyPartRow)).height,
        greaterThanOrEqualTo(kMinInteractiveDimension),
      );
    });

    testWidgets('a part with parts of its own folds on its chevron', (
      tester,
    ) async {
      var taps = 0;
      var toggles = 0;
      await pump(
        tester,
        AssemblyPartRow(
          item: cell,
          depth: 1,
          isExpanded: false,
          onToggle: () => toggles++,
          onTap: () => taps++,
        ),
      );
      await tester.tap(find.byTooltip('Show parts'));
      expect((toggles, taps), (1, 0));

      await tester.tap(find.text('Cell 1'));
      expect((toggles, taps), (1, 1));
    });

    testWidgets('wrapRow wraps the row but leaves the chevron outside', (
      tester,
    ) async {
      const wrapperKey = Key('wrapper');
      await pump(
        tester,
        AssemblyPartRow(
          item: cell,
          depth: 1,
          isExpanded: false,
          onToggle: () {},
          onTap: () {},
          wrapRow: (row) => KeyedSubtree(key: wrapperKey, child: row),
        ),
      );
      final wrapper = find.byKey(wrapperKey);
      expect(
        find.descendant(of: wrapper, matching: find.text('Cell 1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: wrapper, matching: find.byTooltip('Show parts')),
        findsNothing,
      );
    });

    testWidgets('a selected part is filled', (tester) async {
      await pump(
        tester,
        AssemblyPartRow(item: cell, depth: 1, isSelected: true, onTap: () {}),
      );
      final ink = tester.widget<Ink>(
        find.descendant(
          of: find.byType(AssemblyPartRow),
          matching: find.byType(Ink),
        ),
      );
      final scheme = Theme.of(tester.element(find.text('Cell 1'))).colorScheme;
      expect(
        (ink.decoration! as BoxDecoration).color,
        scheme.primaryContainer.withValues(alpha: 0.5),
      );
    });

    testWidgets('deeper parts indent, up to a cap', (tester) async {
      double nameX(int depth) => tester.getTopLeft(find.text('Cell 1')).dx;
      final xs = <double>[];
      for (final depth in [1, 2, 3, 9]) {
        await pump(tester, AssemblyPartRow(item: cell, depth: depth));
        xs.add(nameX(depth));
      }
      expect(xs[1], greaterThan(xs[0]));
      expect(xs[2], greaterThan(xs[1]));
      expect(xs[3], lessThan(xs[0] + 120));
    });

    testWidgets('selection mode ticks the part', (tester) async {
      bool? ticked;
      await pump(
        tester,
        AssemblyPartRow(
          item: cell,
          depth: 1,
          isSelectionMode: true,
          onCheckChanged: (v) => ticked = v,
          onTap: () {},
        ),
      );
      await tester.tap(find.byType(Checkbox));
      expect(ticked, isTrue);
    });

    testWidgets('names the part to a screen reader as one button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, AssemblyPartRow(item: cell, depth: 1, onTap: () {}));
      final node = tester.getSemantics(find.text('Cell 1'));
      expect(node.label, contains('Cell 1'));
      expect(node.label, contains('O2 cell'));
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });
  });
}
