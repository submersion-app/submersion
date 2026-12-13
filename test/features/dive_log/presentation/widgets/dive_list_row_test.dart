import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

final _trimix = DiveSummary(
  id: 'd2',
  diveNumber: 213,
  dateTime: DateTime(2026, 11, 13, 7, 45),
  maxDepth: 47.8,
  runtime: const Duration(minutes: 96),
  siteName: 'Thistlegorm',
  siteCountry: 'Egypt',
  diveMode: DiveMode.ccr,
  diveTypeIds: const ['wreck', 'technical', 'deep'],
  isFavorite: true,
  rating: 5,
  sortTimestamp: 2,
);

final _reef = DiveSummary(
  id: 'd3',
  diveNumber: 212,
  dateTime: DateTime(2026, 11, 12, 16, 30),
  maxDepth: 6.2,
  runtime: const Duration(minutes: 38),
  siteName: 'House reef',
  sortTimestamp: 1,
);

DiveListItem _item(
  DiveSummary summary, {
  ListViewMode? mode,
  double? colorValue,
  bool showDivider = true,
}) => DiveListItem(
  summary: summary,
  diveNumber: summary.diveNumber!,
  viewMode: mode,
  colorValue: colorValue,
  minValueInList: colorValue == null ? null : 0,
  maxValueInList: colorValue == null ? null : 50,
  gradientStartColor: colorValue == null ? null : const Color(0xFF0D1B2A),
  gradientEndColor: colorValue == null ? null : const Color(0xFF0D1B2A),
  showDivider: showDivider,
  diveTypeLabelResolver: (id) => id,
  diveTypeShortLabelResolver: (id) => id.substring(0, 3),
  diveTypeListVisibilityPredicate: (_) => true,
  diveTypeIdOrder: (ids) => ids.toList(),
  onTap: () {},
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  CardColorAttribute colors = CardColorAttribute.none,
  double width = 390,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...await getBaseOverrides(),
        cardColorAttributeProvider.overrideWithValue(colors),
        showMapBackgroundOnDiveCardsProvider.overrideWithValue(false),
        showPhotoBackgroundOnDiveCardsProvider.overrideWithValue(false),
      ],
      locale: const Locale('en'),
      child: child,
    ),
  );
  await tester.pump();
}

void main() {
  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    testWidgets('${mode.name} renders through EntityListItem', (tester) async {
      await _pump(tester, _item(_reef, mode: mode));
      final item = tester.widget<EntityListItem>(find.byType(EntityListItem));
      expect(item.mode, mode);
      expect(item.featureId, 'dives');
    });

    testWidgets('a 48 m trimix CCR dive fits a ${mode.name} row at 390', (
      tester,
    ) async {
      await _pump(tester, _item(_trimix, mode: mode));
      expect(tester.takeException(), isNull);
      expect(find.text('CCR'), findsOneWidget);
      expect(find.text('Thistlegorm'), findsOneWidget);
    });
  }

  testWidgets('a 6 m reef dive with no tags draws no tag chips', (
    tester,
  ) async {
    await _pump(tester, _item(_reef, mode: ListViewMode.detailed));
    expect(find.byType(TagChips), findsNothing);
  });

  testWidgets('the attribute colour fills the row and sets the text colour', (
    tester,
  ) async {
    await _pump(
      tester,
      _item(_reef, mode: ListViewMode.detailed, colorValue: 6.2),
      colors: CardColorAttribute.depth,
    );
    final surface = tester.widget<Material>(
      find.byKey(EntityListItem.surfaceKey),
    );
    expect(surface.color!.toARGB32(), const Color(0xFF0D1B2A).toARGB32());
    final title = tester
        .renderObject<RenderParagraph>(find.text('House reef'))
        .text
        .style!;
    expect(title.color, Colors.white);
  });

  testWidgets('a host card can drop the divider', (tester) async {
    await _pump(tester, _item(_reef, showDivider: false));
    expect(find.byKey(EntityListItem.dividerKey), findsNothing);
  });

  testWidgets('a stored dense mode draws the detailed row', (tester) async {
    await _pump(tester, _item(_reef, mode: ListViewMode.dense));
    expect(
      tester.widget<EntityListItem>(find.byType(EntityListItem)).mode,
      ListViewMode.detailed,
    );
  });
}
