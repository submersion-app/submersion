import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber.dart';
import 'package:submersion/shared/widgets/list_scrubber/scrubber_marker.dart';

import '../../../support/haptics_recorder.dart';

/// Haptic feedback of the list scrubber's thumb (issue #5715).
void main() {
  late ScrollController controller;
  setUp(() => controller = ScrollController());
  tearDown(() => controller.dispose());

  Widget host({required bool enabled}) => HapticsScope(
    enabled: enabled,
    child: MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: 600,
            width: 800,
            child: ListScrubber(
              controller: controller,
              slotCount: 200,
              loadedSlotCount: 200,
              labelFor: (slot) => 'Slot $slot',
              markers: const [
                ScrubberMarker(slot: 0, label: 'Top'),
                ScrubberMarker(slot: 150, label: 'Low'),
              ],
              onScrubEnd: (_) {},
              child: ListView.builder(
                controller: controller,
                itemCount: 200,
                itemExtent: 50,
                itemBuilder: (_, i) => Text('Row $i'),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<TestGesture> grabThumb(WidgetTester tester) async {
    // A scroll shows the thumb.
    await tester.drag(find.byType(ListView), const Offset(0, -10));
    await tester.pump();
    return tester.startGesture(
      tester.getCenter(find.byKey(ListScrubber.thumbKey)),
    );
  }

  testWidgets('grab, entries, a boundary and the end each give feedback', (
    tester,
  ) async {
    const pause = Duration(milliseconds: 100);
    final recorded = recordHaptics();
    await tester.pumpWidget(host(enabled: true));
    final gesture = await grabThumb(tester);
    // The grab is a drag start, which needs the pointer to move first; the
    // move passes entries before slot 150, its only inner boundary.
    await gesture.moveBy(const Offset(0, 276));
    await tester.pump(pause);
    expect(recorded, [Haptic.medium, Haptic.selection]);

    await gesture.moveBy(const Offset(0, 200));
    await tester.pump(pause);
    expect(recorded, [Haptic.medium, Haptic.selection, Haptic.light]);

    await gesture.moveBy(const Offset(0, 600));
    await tester.pump(pause);
    expect(recorded, [
      Haptic.medium,
      Haptic.selection,
      Haptic.light,
      Haptic.light,
    ]);

    await gesture.up();
    await tester.pump();
    expect(recorded, hasLength(4), reason: 'the drop adds nothing');
  });

  testWidgets('stays silent when the setting is off', (tester) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(host(enabled: false));
    final gesture = await grabThumb(tester);
    await gesture.moveBy(const Offset(0, 1000));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(recorded, isEmpty);
  });
}
