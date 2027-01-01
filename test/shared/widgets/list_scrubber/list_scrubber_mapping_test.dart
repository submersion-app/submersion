import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber_mapping.dart';
import 'package:submersion/shared/widgets/list_scrubber/scrubber_marker.dart';

/// An exact slot mapping keeps the list on the slot the thumb names when
/// rows are not evenly spread over the scroll extent (issue #5449).
void main() {
  group('KnotSlotMapping', () {
    // Rows start at slots 0, 4, 7 and 10, at offsets 0, 100, 200 and 300.
    final m = KnotSlotMapping(
      slots: const [0, 4, 7, 10],
      offsets: const [0, 100, 200, 300],
      lastSlot: 12,
    );

    test('a row start maps to its top, both ways', () {
      expect(m.scrollForSlot(4, maxScrollExtent: 1000), 100);
      expect(m.slotForScroll(200, maxScrollExtent: 1000), 7);
      expect(m.slotForScroll(0, maxScrollExtent: 1000), 0);
    });

    test('between knots interpolates both ways', () {
      expect(m.scrollForSlot(5.5, maxScrollExtent: 1000), closeTo(150, 1e-9));
      expect(m.slotForScroll(150, maxScrollExtent: 1000), closeTo(5.5, 1e-9));
    });

    test('past the last knot stays on the last row top', () {
      expect(m.scrollForSlot(12, maxScrollExtent: 1000), 300);
      expect(m.slotForScroll(300, maxScrollExtent: 1000), 10);
    });

    test('knots past the extent collapse to the last slot at the end', () {
      expect(m.slotForScroll(250, maxScrollExtent: 250), 12);
      expect(m.scrollForSlot(10, maxScrollExtent: 250), 250);
      expect(m.scrollForSlot(12, maxScrollExtent: 250), 250);
      // Halfway from slot 7 (200) to the end (250) is halfway to slot 12.
      expect(
        m.slotForScroll(225, maxScrollExtent: 250),
        closeTo(7 + 5 * 0.5, 1e-9),
      );
    });

    test('offsets outside the extent clamp', () {
      expect(m.scrollForSlot(-3, maxScrollExtent: 1000), 0);
      expect(m.slotForScroll(-50, maxScrollExtent: 1000), 0);
      // The end of the extent is the last slot, whatever row it shows.
      expect(m.slotForScroll(5000, maxScrollExtent: 1000), 12);
    });

    test('a single slot maps to zero', () {
      final one = KnotSlotMapping(
        slots: const [0],
        offsets: const [0],
        lastSlot: 0,
      );
      expect(one.scrollForSlot(0, maxScrollExtent: 0), 0);
      expect(one.slotForScroll(0, maxScrollExtent: 0), 0);
    });

    test('no extent puts every slot at the top and the end slot last', () {
      expect(m.scrollForSlot(7, maxScrollExtent: 0), 0);
      expect(m.slotForScroll(0, maxScrollExtent: 0), 12);
    });
  });

  group('ListScrubber with a mapping', () {
    late ScrollController controller;
    setUp(() => controller = ScrollController());
    tearDown(() => controller.dispose());

    const rows = 600;
    const rowHeight = 40.0;
    const header = 500.0;
    const viewport = 600.0;
    const track = viewport - 48;

    // Row i sits under a 500 px header, so the straight line would be off.
    final mapping = KnotSlotMapping(
      slots: [for (var i = 0; i < rows; i++) i],
      offsets: [for (var i = 0; i < rows; i++) header + i * rowHeight],
      lastSlot: rows - 1,
    );

    Widget host({int loaded = rows}) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: viewport,
            width: 800,
            child: ListScrubber(
              controller: controller,
              slotCount: rows,
              loadedSlotCount: loaded,
              mapping: mapping,
              labelFor: (slot) => 'Slot $slot',
              markers: const [ScrubberMarker(slot: 0, label: 'Top')],
              onScrubEnd: (_) {},
              child: ListView.builder(
                controller: controller,
                padding: const EdgeInsets.only(top: header),
                itemCount: rows,
                itemExtent: rowHeight,
                itemBuilder: (_, i) => Text('Row $i'),
              ),
            ),
          ),
        ),
      ),
    );

    double thumbTop(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(ListScrubber.thumbKey)).dy -
        tester.getTopLeft(find.byType(ListScrubber)).dy;

    testWidgets('the thumb follows the mapping as the list scrolls', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      controller.jumpTo(header + 300 * rowHeight);
      await tester.pump();
      expect(thumbTop(tester), closeTo(300 / (rows - 1) * track, 0.01));
      await tester.pump(ListScrubber.idleHide);
    });

    testWidgets('a drag scrolls the list to the row the panel names', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      controller.jumpTo(header);
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(ListScrubber.thumbKey)),
      );
      await gesture.moveBy(const Offset(0, 20));
      await gesture.moveBy(const Offset(0, 90));
      await tester.pump();

      final shown = tester
          .widget<Text>(find.byKey(ListScrubber.currentValueKey))
          .data!;
      final slot = int.parse(shown.substring('Slot '.length));
      expect(slot, greaterThan(50));
      expect((controller.offset - header) / rowHeight, closeTo(slot, 0.5));

      await gesture.up();
      await tester.pump(ListScrubber.idleHide);
    });

    // The mapping covers every row the list holds; the slots the scrubber
    // may name stop where its index stops matching them.
    testWidgets('the thumb stays within the loaded slots past them', (
      tester,
    ) async {
      await tester.pumpWidget(host(loaded: 50));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(thumbTop(tester), closeTo(49 / (rows - 1) * track, 0.01));
      await tester.pump(ListScrubber.idleHide);
    });
  });
}
