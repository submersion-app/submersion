import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/presentation/widgets/site_hero_band.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// The top of Site Details for a site with a cover photo: the photo and the
/// map joined in one band (issue #5906).
void main() {
  final photo = testMediaItem(id: 'm1', siteId: 's1');
  const mapKey = Key('map');

  Future<void> pumpHero(
    WidgetTester tester, {
    required double width,
    bool withMap = true,
  }) async {
    tester.view.physicalSize = Size(width, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await mediaTestApp(
        home: Scaffold(
          body: Column(
            children: [
              SiteHeroBand(
                cover: photo,
                title: 'Alice in Wonderland',
                map: withMap
                    ? const ColoredBox(key: mapKey, color: Colors.green)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('on a wide pane the photo and the map share one row', (
    tester,
  ) async {
    await pumpHero(tester, width: 900);

    final photoRect = tester.getRect(find.byType(CoverBand));
    final mapRect = tester.getRect(find.byKey(mapKey));
    // One band: the same top and the same height, the map to the right.
    expect(mapRect.top, photoRect.top);
    expect(mapRect.height, photoRect.height);
    expect(mapRect.left, greaterThanOrEqualTo(photoRect.right));
    expect(mapRect.left - photoRect.right, lessThan(4));
    // The photo leads, at about twice the map's width.
    expect(photoRect.width / mapRect.width, closeTo(2, 0.1));
    // Sized as the band alone would be across the photo and the map.
    expect(
      photoRect.height,
      CoverBand.heightFor(mapRect.right - photoRect.left),
    );
    expect(find.text('Alice in Wonderland'), findsOneWidget);
  });

  testWidgets('a long name takes two lines beside the map', (tester) async {
    await pumpHero(tester, width: 900);

    final title = tester.widget<Text>(find.text('Alice in Wonderland'));
    expect(title.maxLines, 2);
  });

  testWidgets('on a phone the map sits flush under the photo', (tester) async {
    await pumpHero(tester, width: 375);

    final photoRect = tester.getRect(find.byType(CoverBand));
    final mapRect = tester.getRect(find.byKey(mapKey));
    expect(mapRect.top, greaterThanOrEqualTo(photoRect.bottom));
    expect(mapRect.top - photoRect.bottom, lessThan(4));
    expect(mapRect.width, photoRect.width);
    expect(mapRect.height, kSiteHeroStackedMapHeight);
  });

  testWidgets('a site with no coordinates shows the photo alone', (
    tester,
  ) async {
    await pumpHero(tester, width: 900, withMap: false);

    expect(find.byKey(mapKey), findsNothing);
    // The whole card's width, short of only the card's own margin.
    expect(
      tester.getSize(find.byType(CoverBand)).width,
      greaterThan(tester.getSize(find.byType(SiteHeroBand)).width - 16),
    );
    expect(find.text('Alice in Wonderland'), findsOneWidget);
  });
}
