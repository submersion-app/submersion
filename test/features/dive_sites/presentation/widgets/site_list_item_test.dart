import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_with_dive_count.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_list_item.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

const _located = SiteWithDiveCount(
  site: DiveSite(
    id: 's1',
    name: 'Located Reef',
    country: 'Belize',
    location: GeoPoint(17.3155, -87.5346),
  ),
  diveCount: 6,
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool map = false,
  double width = 390,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...await getBaseOverrides(),
        showMapBackgroundOnSiteCardsProvider.overrideWithValue(map),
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
      await _pump(tester, SiteListItem(entry: _located, mode: mode));
      final item = tester.widget<EntityListItem>(find.byType(EntityListItem));
      expect(item.mode, mode);
      expect(item.featureId, 'sites');
    });
  }

  testWidgets('the map background shows on an untinted row', (tester) async {
    await _pump(tester, const SiteListItem(entry: _located), map: true);
    expect(find.byType(FlutterMap), findsWidgets);
  });

  testWidgets('the map background goes when the row is selected', (
    tester,
  ) async {
    await _pump(
      tester,
      const SiteListItem(entry: _located, isSelected: true),
      map: true,
    );
    expect(find.byType(FlutterMap), findsNothing);
  });

  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    testWidgets('a 60-character site name fits a ${mode.name} row at 320', (
      tester,
    ) async {
      const name = 'Ras Mohammed, Shark and Yolanda Reef via the Anemone City';
      await _pump(
        tester,
        SiteListItem(
          mode: mode,
          entry: const SiteWithDiveCount(
            site: DiveSite(id: 's2', name: name, rating: 5),
            diveCount: 3,
          ),
        ),
        width: 320,
      );
      expect(tester.takeException(), isNull);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
      // Detailed wraps the whole name; compact ellipsizes it on one line.
      expect(paragraph.didExceedMaxLines, mode == ListViewMode.compact);
    });
  }

  testWidgets('a screen reader hears the dive count', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const SiteListItem(entry: _located));
    expect(find.bySemanticsLabel(RegExp('6 dives')), findsOneWidget);
    handle.dispose();
  });
}
