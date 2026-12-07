import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/ui/trackpad_zoom_recognizer.dart';

void main() {
  Future<({List<double> zooms, List<double> pans})> pumpRecognizer(
    WidgetTester tester,
  ) async {
    final pans = <double>[];
    final zooms = <double>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            TrackpadZoomGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  TrackpadZoomGestureRecognizer
                >(TrackpadZoomGestureRecognizer.new, (r) {
                  r.onPan = (_, dx) => pans.add(dx);
                  r.onZoom = (_, delta) => zooms.add(delta);
                }),
          },
          child: const SizedBox(width: 400, height: 300),
        ),
      ),
    );
    return (zooms: zooms, pans: pans);
  }

  // Windows reports a touchpad pinch through DirectManipulation, whose content
  // transform zooms about the fingers: scaling by s about a point c also
  // translates the content by c * (1 - s). Flutter passes that translation on
  // as the gesture's pan, so a pinch arrives with a large pan alongside it.
  Offset windowsPinchPan(Offset centroid, double scale) =>
      centroid * (1 - scale);

  testWidgets('a Windows pinch-out zooms in despite its induced pan', (
    tester,
  ) async {
    final (:zooms, :pans) = await pumpRecognizer(tester);
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(200, 150);
    const centroid = Offset(600, 400);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    for (final scale in [1.1, 1.25, 1.5]) {
      await tester.sendEventToBinding(
        pointer.panZoomUpdate(
          at,
          pan: windowsPinchPan(centroid, scale),
          scale: scale,
        ),
      );
    }
    await tester.sendEventToBinding(pointer.panZoomEnd());

    expect(zooms, everyElement(greaterThan(0)));
    expect(
      zooms.fold(0.0, (a, b) => a + b),
      closeTo(math.log(1.5) / math.ln2, 1e-9),
    );
    // The induced sideways movement is not a swipe either.
    expect(pans, isEmpty);
  });

  testWidgets('a Windows pinch-in zooms out despite its induced pan', (
    tester,
  ) async {
    final (:zooms, pans: _) = await pumpRecognizer(tester);
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(200, 150);
    const centroid = Offset(600, 400);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    for (final scale in [0.9, 0.75, 0.5]) {
      await tester.sendEventToBinding(
        pointer.panZoomUpdate(
          at,
          pan: windowsPinchPan(centroid, scale),
          scale: scale,
        ),
      );
    }
    await tester.sendEventToBinding(pointer.panZoomEnd());

    expect(zooms, everyElement(lessThan(0)));
    expect(zooms.fold(0.0, (a, b) => a + b), closeTo(-1.0, 1e-9));
  });

  testWidgets('a two-finger vertical scroll still zooms', (tester) async {
    final (:zooms, pans: _) = await pumpRecognizer(tester);
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(200, 150);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, 100)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());

    expect(zooms, [closeTo(1.0, 1e-9)]);
  });

  testWidgets('a scroll that turns into a pinch stops scrolling', (
    tester,
  ) async {
    final (:zooms, pans: _) = await pumpRecognizer(tester);
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(200, 150);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, 50)),
    );
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, -150), scale: 2),
    );
    // Back to scale 1.0 with more pan: still the same pinch gesture.
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, 250)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());

    expect(zooms, [
      closeTo(0.5, 1e-9),
      closeTo(1.0, 1e-9),
      closeTo(-1.0, 1e-9),
    ]);
  });

  testWidgets('a pinch gesture does not carry into the next scroll', (
    tester,
  ) async {
    final (:zooms, pans: _) = await pumpRecognizer(tester);
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(200, 150);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, -200), scale: 1.5),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());
    zooms.clear();

    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, 100)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());

    expect(zooms, [closeTo(1.0, 1e-9)]);
  });

  testWidgets('a sideways two-finger swipe reports a horizontal pan', (
    tester,
  ) async {
    final pans = <double>[];
    final zooms = <double>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            TrackpadZoomGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  TrackpadZoomGestureRecognizer
                >(TrackpadZoomGestureRecognizer.new, (r) {
                  r.onPan = (_, dx) => pans.add(dx);
                  r.onZoom = (_, delta) => zooms.add(delta);
                }),
          },
          child: const SizedBox(width: 400, height: 300),
        ),
      ),
    );

    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const at = Offset(200, 150);
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(-30, 0)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());

    expect(pans, [-30]);
    // No vertical movement, so no zoom.
    expect(zooms.every((z) => z == 0), isTrue);
  });

  group('claimsGestureAt and wouldAct', () {
    const double top = 120;
    const double left = 30;
    // (200, 150) in the detector.
    const inDetector = Offset(200 + left, 150 + top);

    // The zoomable area sits in a scrolling page, so a gesture the recognizer
    // leaves alone scrolls the page instead. It is inset from the window
    // origin so a window position and a detector-local one differ.
    Future<({List<double> zooms, ScrollController page})> pumpInPage(
      WidgetTester tester, {
      bool Function(Offset localPosition)? claimsGestureAt,
      bool Function(Offset localPosition, double zoomDelta, double dx)?
      wouldAct,
    }) async {
      final zooms = <double>[];
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ListView(
            controller: page,
            children: [
              const SizedBox(height: top),
              Padding(
                padding: const EdgeInsets.only(left: left),
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    TrackpadZoomGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          TrackpadZoomGestureRecognizer
                        >(TrackpadZoomGestureRecognizer.new, (r) {
                          r.onZoom = (_, delta) => zooms.add(delta);
                          r.claimsGestureAt = claimsGestureAt;
                          r.wouldAct = wouldAct;
                        }),
                  },
                  child: const SizedBox(width: 400, height: 300),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      );
      return (zooms: zooms, page: page);
    }

    /// Fingers moving up: a zoom out, or a page scroll down.
    Future<void> scrollAt(
      WidgetTester tester,
      Offset at, {
      bool leadingStill = false,
    }) async {
      final pointer = TestPointer(1, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pointer.panZoomStart(at));
      if (leadingStill) {
        await tester.sendEventToBinding(pointer.panZoomUpdate(at));
        await tester.pump();
      }
      for (var i = 1; i <= 3; i++) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(at, pan: Offset(0, -40.0 * i)),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pumpAndSettle();
    }

    testWidgets('a gesture starting where it claims zooms, not scrolls', (
      tester,
    ) async {
      final (:zooms, :page) = await pumpInPage(
        tester,
        claimsGestureAt: (_) => true,
      );
      await scrollAt(tester, inDetector);

      expect(zooms.where((z) => z != 0), isNotEmpty);
      expect(page.offset, 0);
    });

    testWidgets('a gesture starting where it does not claim scrolls the '
        'page and never zooms', (tester) async {
      final starts = <Offset>[];
      final (:zooms, :page) = await pumpInPage(
        tester,
        claimsGestureAt: (at) {
          starts.add(at);
          return false;
        },
      );
      await scrollAt(tester, inDetector);

      // Asked once, with the start position local to the detector.
      expect(starts, [const Offset(200, 150)]);
      expect(zooms, isEmpty);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('a gesture whose first move would act is claimed', (
      tester,
    ) async {
      final asked = <double>[];
      final (:zooms, :page) = await pumpInPage(
        tester,
        wouldAct: (_, zoomDelta, dx) {
          asked.add(zoomDelta);
          return true;
        },
      );
      await scrollAt(tester, inDetector);

      expect(asked, hasLength(1), reason: 'asked once, at the first move');
      expect(asked.single, lessThan(0));
      expect(zooms, hasLength(3));
      expect(page.offset, 0);
    });

    testWidgets('a gesture whose first move would do nothing is left to the '
        'page', (tester) async {
      final (:zooms, :page) = await pumpInPage(
        tester,
        wouldAct: (_, _, _) => false,
      );
      await scrollAt(tester, inDetector);

      expect(zooms, isEmpty);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('a still first update does not decide the gesture', (
      tester,
    ) async {
      final asked = <double>[];
      final (zooms: _, :page) = await pumpInPage(
        tester,
        wouldAct: (_, zoomDelta, _) {
          asked.add(zoomDelta);
          return false;
        },
      );
      await scrollAt(tester, inDetector, leadingStill: true);

      expect(asked, hasLength(1));
      expect(asked.single, isNot(0));
      expect(page.offset, greaterThan(0));
    });
  });
}
