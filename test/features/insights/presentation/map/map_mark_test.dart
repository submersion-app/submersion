import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/core/providers/provider.dart';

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
    final placed = <String, Rect>{
      'photos': boxAt(MapMarkSlot.photos(square), square),
      'routes': boxAt(
        MapMarkSlot.routes(Size.square(MapMark.extentFor(22))),
        Size.square(MapMark.extentFor(22)),
      ),
      'records': boxAt(
        MapMarkSlot.records(MapLabelMark.extent),
        MapLabelMark.extent,
      ),
      'planned': boxAt(MapMarkSlot.planned(square), square),
      'sightings': boxAt(MapMarkSlot.sightings(large), large),
      'trips': boxAt(
        MapMarkSlot.trips(MapLabelMark.extent),
        MapLabelMark.extent,
      ),
    };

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
  });
}
