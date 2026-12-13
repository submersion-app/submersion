import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_chips.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_tile.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';

const _item = EquipmentItem(
  id: 'e1',
  name: 'Apeks XTX50',
  type: EquipmentType.regulator,
  brand: 'Apeks',
  model: 'XTX50 DST',
);

final _tags = [
  Tag(
    id: 't1',
    name: 'Travel',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
];

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...(await getBaseOverrides()).cast(),
        equipmentRollupClockProvider.overrideWith((ref) async => {}),
        equipmentComponentsIndexProvider.overrideWith(
          (ref) async => ComponentsIndex.empty,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ListView(children: [child])),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    testWidgets('${mode.name} renders through EntityListItem', (tester) async {
      await _pump(tester, EquipmentListTile(item: _item, mode: mode));
      final row = tester.widget<EntityListItem>(find.byType(EntityListItem));
      expect(row.mode, mode);
      expect(row.featureId, 'equipment');
      expect(find.byType(Card), findsNothing);
    });
  }

  testWidgets('the title uses titleMedium, not the ListTile bodyLarge', (
    tester,
  ) async {
    await _pump(tester, const EquipmentListTile(item: _item));
    final style = tester
        .renderObject<RenderParagraph>(find.text('Apeks XTX50'))
        .text
        .style!;
    final role = Theme.of(
      tester.element(find.byType(EquipmentListTile)),
    ).textTheme.titleMedium!;
    expect(style.fontSize, role.fontSize);
    expect(style.fontWeight, FontWeight.w600);
  });

  testWidgets('a detailed row shows its tags, a compact one does not', (
    tester,
  ) async {
    await _pump(tester, EquipmentListTile(item: _item, tags: _tags));
    expect(find.byType(TagChips), findsOneWidget);
    await _pump(
      tester,
      EquipmentListTile(item: _item, tags: _tags, mode: ListViewMode.compact),
    );
    expect(find.byType(TagChips), findsNothing);
  });

  testWidgets('the type label sits in the trailing block', (tester) async {
    await _pump(tester, const EquipmentListTile(item: _item));
    expect(find.text('Regulator'), findsOneWidget);
  });

  testWidgets('a compact row keeps its assembly chips on line two', (
    tester,
  ) async {
    await _pump(
      tester,
      const EquipmentListTile(
        item: _item,
        partCount: 3,
        mode: ListViewMode.compact,
      ),
    );
    expect(find.byType(AssemblyChips), findsOneWidget);
  });
}
