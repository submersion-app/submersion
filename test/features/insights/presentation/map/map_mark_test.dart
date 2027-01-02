import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: Center(child: child),
    ),
  );

  group('MapMark', () {
    test('a mark\'s box is its shape and a small margin', () {
      expect(MapMark.extentFor(22), 32);
      expect(MapMark.extentFor(40), 50);
    });

    testWidgets('the whole box takes the tap', (tester) async {
      var taps = 0;
      await pump(
        tester,
        SizedBox.square(
          dimension: MapMark.extentFor(26),
          child: MapMark(
            shape: MapMarkShape.square,
            color: MapDataColors.photos,
            semanticsLabel: 'x',
            size: 26,
            onTap: () => taps++,
          ),
        ),
      );
      final box = tester.getRect(find.byType(MapMark));
      await tester.tapAt(box.center);
      await tester.tapAt(box.bottomRight - const Offset(2, 2));
      expect(taps, 2);
    });

    testWidgets('a mark is a button with its label, and a tap calls onTap', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await pump(
        tester,
        SizedBox.square(
          dimension: MapMark.extentFor(22),
          child: MapMark(
            shape: MapMarkShape.diamond,
            color: MapDataColors.sightings,
            semanticsLabel: 'Species sightings, 4, Salt Pier',
            onTap: () => taps++,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(MapMark)),
        matchesSemantics(
          label: 'Species sightings, 4, Salt Pier',
          isButton: true,
          hasTapAction: true,
          hasSelectedState: true,
        ),
      );
      await tester.tap(find.byType(MapMark));
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('a pill carries its count inside and a hexagon as a corner '
        'badge', (tester) async {
      await pump(
        tester,
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 40,
              child: MapMark(
                shape: MapMarkShape.pill,
                color: MapDataColors.findingsCaution,
                semanticsLabel: 'findings',
                size: 28,
                label: '12',
              ),
            ),
            SizedBox.square(
              dimension: 40,
              child: MapMark(
                shape: MapMarkShape.hexagon,
                color: MapDataColors.incidentsMinor,
                semanticsLabel: 'near-misses',
                icon: Icons.priority_high,
                label: '3',
              ),
            ),
          ],
        ),
      );
      expect(
        find.descendant(of: find.byType(FittedBox), matching: find.text('12')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(Positioned), matching: find.text('3')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(FittedBox), matching: find.text('3')),
        findsNothing,
      );
      // The hexagon keeps its icon under the badge.
      expect(find.byIcon(Icons.priority_high), findsOneWidget);
    });

    testWidgets('a hollow mark paints and keeps its tap target', (
      tester,
    ) async {
      var taps = 0;
      await pump(
        tester,
        SizedBox.square(
          dimension: MapMark.extentFor(16),
          child: MapMark(
            shape: MapMarkShape.cross,
            color: MapDataColors.chambers,
            semanticsLabel: 'chamber',
            size: 16,
            hollow: true,
            onTap: () => taps++,
          ),
        ),
      );
      await tester.tap(find.byType(MapMark));
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every shape paints without error at 12, 22 and 40 px, '
        'filled and hollow', (tester) async {
      await pump(
        tester,
        SingleChildScrollView(
          child: Wrap(
            children: [
              for (final shape in MapMarkShape.values)
                for (final size in [12.0, 22.0, 40.0])
                  for (final hollow in [false, true])
                    SizedBox.square(
                      dimension: MapMark.extentFor(size),
                      child: MapMark(
                        shape: shape,
                        color: MapDataColors.wishList,
                        semanticsLabel: '$shape',
                        size: size,
                        hollow: hollow,
                        selected: size == 22,
                      ),
                    ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byType(MapMark),
        findsNWidgets(MapMarkShape.values.length * 6),
      );
    });

    testWidgets('a count is drawn when given, for every shape', (tester) async {
      for (final shape in MapMarkShape.values) {
        await pump(
          tester,
          SizedBox.square(
            dimension: MapMark.extentFor(24),
            child: MapMark(
              shape: shape,
              color: MapDataColors.photos,
              semanticsLabel: 'x',
              size: 24,
              label: '48',
            ),
          ),
        );
        expect(find.text('48'), findsOneWidget, reason: shape.name);
        expect(tester.takeException(), isNull, reason: shape.name);
      }
    });

    testWidgets('a corner count of any length sits beside a small shape, '
        'not across it', (tester) async {
      // A merged mark's count: 2 dives, 214, or 15,000 shortened.
      for (final label in ['2', '214', '15K']) {
        await pump(
          tester,
          SizedBox.square(
            dimension: MapMark.extentFor(18),
            child: MapMark(
              shape: MapMarkShape.triangleDown,
              color: MapDataColors.entryExit,
              semanticsLabel: 'x',
              size: 18,
              label: label,
            ),
          ),
        );
        final shape = tester.getRect(
          find.descendant(
            of: find.byType(MapMark),
            matching: find.byType(CustomPaint),
          ),
        );
        final badge = tester.getRect(
          find.ancestor(of: find.text(label), matching: find.byType(Container)),
        );
        // It covers the shape's top right corner and grows away from it.
        expect(badge.left, shape.right - 8, reason: label);
      }
    });

    testWidgets('an icon is drawn for a glyph', (tester) async {
      await pump(
        tester,
        SizedBox.square(
          dimension: MapMark.extentFor(22),
          child: const MapMark(
            shape: MapMarkShape.glyph,
            color: MapDataColors.gpsTrack,
            semanticsLabel: 'x',
            icon: Icons.directions_boat_outlined,
          ),
        ),
      );
      expect(find.byIcon(Icons.directions_boat_outlined), findsOneWidget);
    });

    testWidgets('a selected mark reports it', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        SizedBox.square(
          dimension: MapMark.extentFor(22),
          child: const MapMark(
            shape: MapMarkShape.square,
            color: MapDataColors.photos,
            semanticsLabel: 'x',
            selected: true,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(MapMark)),
        matchesSemantics(
          label: 'x',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
        ),
      );
      handle.dispose();
    });
  });

  group('MapMarkSlot', () {
    /// The box a marker of [size] occupies around its position (the
    /// origin) at [alignment]: flutter_map puts the box's centre at half
    /// its size times the alignment.
    Rect boxAt(Alignment alignment, Size size) => Rect.fromCenter(
      center: Offset(
        alignment.x * size.width / 2,
        alignment.y * size.height / 2,
      ),
      width: size.width,
      height: size.height,
    );

    final square = Size.square(MapMark.extentFor(26));
    // The largest a sightings diamond's box grows.
    final large = Size.square(MapMark.extentFor(40));
    // The box of a near-miss hexagon, a findings pill or a wish star.
    final mark = Size.square(MapMark.extentFor(28));
    final track = Size.square(MapMark.extentFor(22));
    Map<String, Rect> placesWith(Size label) => {
      'photos': boxAt(MapMarkSlot.photos(square), square),
      'routes': boxAt(MapMarkSlot.routes(track), track),
      'tracks': boxAt(MapMarkSlot.tracks(track), track),
      'records': boxAt(MapMarkSlot.records(label), label),
      'planned': boxAt(MapMarkSlot.planned(square), square),
      'sightings': boxAt(MapMarkSlot.sightings(large), large),
      'trips': boxAt(MapMarkSlot.trips(label), label),
      'incidents': boxAt(MapMarkSlot.incidents(mark), mark),
      'findings': boxAt(MapMarkSlot.findings(mark), mark),
      'wishes': boxAt(MapMarkSlot.wishes(mark), mark),
    };
    final placed = placesWith(MapLabelMark.extent);

    test('every place leaves the position and the smallest site bubble '
        'clear', () {
      // The smallest bubble's radius.
      const bubble = Rect.fromLTRB(-6, -6, 6, 6);
      for (final MapEntry(:key, :value) in placed.entries) {
        expect(value.overlaps(bubble), isFalse, reason: key);
      }
    });

    test('no two places overlap, at the largest sizes', () {
      final names = placed.keys.toList();
      for (var i = 0; i < names.length; i++) {
        for (var j = i + 1; j < names.length; j++) {
          expect(
            placed[names[i]]!.overlaps(placed[names[j]]!),
            isFalse,
            reason: '${names[i]} and ${names[j]}',
          );
        }
      }
    });

    test('the places stay apart at twice the text size', () {
      final atTwice = placesWith(
        MapLabelMark.extentFor(const TextScaler.linear(2)),
      );
      final names = atTwice.keys.toList();
      for (var i = 0; i < names.length; i++) {
        for (var j = i + 1; j < names.length; j++) {
          expect(
            atTwice[names[i]]!.overlaps(atTwice[names[j]]!),
            isFalse,
            reason: '${names[i]} and ${names[j]}',
          );
        }
      }
    });

    test('the new places grow away from the site', () {
      final small = Size.square(MapMark.extentFor(18));
      expect(
        boxAt(MapMarkSlot.incidents(small), small).bottomRight,
        boxAt(MapMarkSlot.incidents(mark), mark).bottomRight,
      );
      expect(
        boxAt(MapMarkSlot.findings(small), small).topRight,
        boxAt(MapMarkSlot.findings(mark), mark).topRight,
      );
      expect(
        boxAt(MapMarkSlot.wishes(small), small).topLeft,
        boxAt(MapMarkSlot.wishes(mark), mark).topLeft,
      );
    });

    test('a place grows outward: a larger mark keeps its near edge', () {
      final small = Size.square(MapMark.extentFor(18));
      expect(
        boxAt(MapMarkSlot.sightings(small), small).topLeft,
        boxAt(MapMarkSlot.sightings(large), large).topLeft,
      );
      expect(
        boxAt(MapMarkSlot.planned(small), small).topRight,
        boxAt(MapMarkSlot.planned(large), large).topRight,
      );
    });

    test('a mark on its own position is centred on it', () {
      expect(boxAt(MapMarkSlot.own(square), square).center, Offset.zero);
    });
  });

  group('MapLabelMark', () {
    testWidgets('a long label is cut to one line without overflowing', (
      tester,
    ) async {
      await pump(
        tester,
        SizedBox.fromSize(
          size: MapLabelMark.extent,
          child: MapLabelMark(
            text: 'A very long trip name ' * 6,
            color: MapDataColors.trips,
            semanticsLabel: 'Trips, a long name',
            alignment: Alignment.topCenter,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(find.byType(Text));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
    });

    test('at the default text size the box is the plain extent', () {
      expect(MapLabelMark.extentFor(TextScaler.noScaling), MapLabelMark.extent);
    });

    testWidgets('at a large text size the selected label still shows its '
        'whole line', (tester) async {
      const scaler = TextScaler.linear(2);
      await pump(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: scaler),
            child: SizedBox.fromSize(
              size: MapLabelMark.extentFor(scaler),
              child: const MapLabelMark(
                text: 'Deepest 40 m',
                color: MapDataColors.records,
                semanticsLabel: 'Records, Deepest 40 m',
                selected: true,
              ),
            ),
          ),
        ),
      );
      final line = tester.renderObject<RenderParagraph>(
        find.text('Deepest 40 m'),
      );
      expect(
        line.size.height,
        greaterThanOrEqualTo(line.getMaxIntrinsicHeight(double.infinity)),
      );
    });
  });

  group('MapLegendBlock', () {
    testWidgets('shows its title, rows and notes', (tester) async {
      await pump(
        tester,
        const MapLegendBlock(
          title: 'Photos',
          rows: [(SizedBox(width: 12, height: 12), 'Photos taken here')],
          notes: ['3 photos have no position'],
        ),
      );
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('Photos taken here'), findsOneWidget);
      expect(find.text('3 photos have no position'), findsOneWidget);
    });

    testWidgets('async shows None in this view when empty', (tester) async {
      await pump(
        tester,
        MapLegendBlock.async<List<int>>(
          title: 'Photos',
          value: const AsyncData([]),
          isEmpty: (v) => v.isEmpty,
          data: (v) => const MapLegendBlock(title: 'Photos'),
          onRetry: () {},
        ),
      );
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('None in this view'), findsOneWidget);
    });

    testWidgets('async shows the block for data', (tester) async {
      await pump(
        tester,
        MapLegendBlock.async<List<int>>(
          title: 'Photos',
          value: const AsyncData([1]),
          isEmpty: (v) => v.isEmpty,
          data: (v) => const MapLegendBlock(title: 'Photos', notes: ['one']),
          onRetry: () {},
        ),
      );
      expect(find.text('one'), findsOneWidget);
      expect(find.text('None in this view'), findsNothing);
    });

    testWidgets('async shows the failure and retries', (tester) async {
      var retries = 0;
      await pump(
        tester,
        MapLegendBlock.async<List<int>>(
          title: 'Photos',
          value: const AsyncError('boom', StackTrace.empty),
          isEmpty: (v) => v.isEmpty,
          data: (v) => const MapLegendBlock(title: 'Photos'),
          onRetry: () => retries++,
        ),
      );
      expect(find.text("Couldn't load this layer"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(retries, 1);
    });

    testWidgets('async shows only the title while loading', (tester) async {
      await pump(
        tester,
        MapLegendBlock.async<List<int>>(
          title: 'Photos',
          value: const AsyncLoading(),
          isEmpty: (v) => v.isEmpty,
          data: (v) => const MapLegendBlock(title: 'Photos', notes: ['one']),
          onRetry: () {},
        ),
      );
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('one'), findsNothing);
      expect(find.text('None in this view'), findsNothing);
    });
  });

  group('MapRecordCard', () {
    testWidgets('shows its title, facts, body and actions', (tester) async {
      var opened = 0;
      await pump(
        tester,
        MapRecordCard(
          title: 'Red Sea north, 2024',
          facts: const ['12 dives', 'Liveaboard'],
          body: const Text('body'),
          actions: [
            TextButton(onPressed: () => opened++, child: const Text('Open')),
          ],
        ),
      );
      expect(find.text('Red Sea north, 2024'), findsOneWidget);
      expect(find.text('12 dives \u2022 Liveaboard'), findsOneWidget);
      expect(find.text('body'), findsOneWidget);
      await tester.tap(find.text('Open'));
      expect(opened, 1);
    });

    testWidgets('its title, facts and body start on one line, in either '
        'reading direction', (tester) async {
      for (final direction in TextDirection.values) {
        await pump(
          tester,
          Directionality(
            textDirection: direction,
            child: const MapRecordCard(
              title: 'Salt Pier',
              facts: ['12 dives'],
              body: Text('body'),
            ),
          ),
        );
        double start(String text) {
          final rect = tester.getRect(find.text(text));
          return direction == TextDirection.ltr ? rect.left : rect.right;
        }

        expect(start('12 dives'), start('Salt Pier'), reason: '$direction');
        expect(start('body'), start('Salt Pier'), reason: '$direction');
      }
    });

    testWidgets('a long title does not overflow at phone width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        MapRecordCard(title: 'A very long site name ' * 8, facts: const []),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('in less height than it needs, the card keeps its title '
        'and actions and its body scrolls', (tester) async {
      await pump(
        tester,
        Center(
          child: SizedBox(
            height: 220,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: MapRecordCard(
                title: 'Salt Pier',
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 8; i++)
                      SizedBox(height: 48, child: Text('row $i')),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () {}, child: const Text('Open')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final card = find.byKey(const ValueKey('map_record_card'));
      expect(tester.getSize(card).height, lessThanOrEqualTo(220));
      expect(find.text('Salt Pier').hitTestable(), findsOneWidget);
      expect(find.text('Open').hitTestable(), findsOneWidget);
      // The last row is below the fold until the body is scrolled to it.
      expect(find.text('row 7').hitTestable(), findsNothing);
      await tester.dragUntilVisible(
        find.text('row 7'),
        find.descendant(of: card, matching: find.byType(Scrollable)),
        const Offset(0, -80),
      );
      expect(find.text('row 7').hitTestable(), findsOneWidget);
    });

    testWidgets('with room to spare the card is only as tall as its '
        'content', (tester) async {
      await pump(
        tester,
        const Center(
          child: SizedBox(
            height: 500,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: MapRecordCard(title: 'Salt Pier', body: Text('body')),
            ),
          ),
        ),
      );
      final card = find.byKey(const ValueKey('map_record_card'));
      expect(tester.getSize(card).height, lessThan(120));
    });
  });

  group('mapMarkCount', () {
    final en = lookupAppLocalizations(const Locale('en'));

    test('a count under a thousand is written out', () {
      expect(mapMarkCount(en, 7), '7');
      expect(mapMarkCount(en, 999), '999');
    });

    test('a larger count is shortened, so it still fits a mark', () {
      expect(mapMarkCount(en, 1000), '1K');
      // Four digits already fit as well as "1.2K" would.
      expect(mapMarkCount(en, 1200), '1200');
      expect(mapMarkCount(en, 12400), '12K');
      expect(mapMarkCount(en, 60000), '60K');
      expect(mapMarkCount(en, 124000), '124K');
      expect(mapMarkCount(en, 1240000), '1.2M');
      // Never longer than four characters in English.
      for (final n in [1000, 9999, 12400, 99999, 124000, 999999, 1240000]) {
        expect(mapMarkCount(en, n).length, lessThanOrEqualTo(4), reason: '$n');
      }
    });

    test('in every language the app ships a large count is never longer '
        'than the number itself', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final n in [1000, 15000, 124000, 1500000]) {
          final text = mapMarkCount(l10n, n);
          expect(text, isNotEmpty, reason: '$locale $n');
          expect(
            text.length,
            lessThanOrEqualTo('$n'.length),
            reason: '$locale $n gave $text',
          );
        }
      }
    });

    test('a language whose short form is no shorter keeps the number', () {
      // German writes thousands whole, and Arabic's short form is a word.
      expect(
        mapMarkCount(lookupAppLocalizations(const Locale('de')), 15000),
        '15000',
      );
      expect(
        mapMarkCount(lookupAppLocalizations(const Locale('ar')), 15000),
        '15000',
      );
    });
  });
}
