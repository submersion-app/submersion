import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/ui/trackpad_zoom.dart';
import 'package:submersion/core/ui/chart_viewport.dart';

// Data fraction (0..1 of total range) currently under a focal point that sits
// at `focal` (0..1) of the visible window.
double _dataUnderFocal(double offset, double zoom, double focal) =>
    offset + focal / zoom;

void main() {
  group('ChartViewport', () {
    test('reset is unzoomed at the origin', () {
      const vp = ChartViewport.reset;
      expect(vp.zoom, 1.0);
      expect(vp.offsetX, 0.0);
      expect(vp.offsetY, 0.0);
      expect(vp.isZoomed, isFalse);
      expect(vp.visibleWidth, 1.0);
      expect(vp.visibleHeight, 1.0);
    });

    test('zoomedAt center keeps the center centered', () {
      final vp = ChartViewport.reset.zoomedAt(0.5, 0.5, 2);
      expect(vp.zoom, 2.0);
      expect(vp.offsetX, closeTo(0.25, 1e-9));
      expect(vp.offsetY, closeTo(0.25, 1e-9));
      expect(vp.isZoomed, isTrue);
    });

    test('zoomedAt top-left pins the top-left corner', () {
      final vp = ChartViewport.reset.zoomedAt(0, 0, 2);
      expect(vp.offsetX, closeTo(0.0, 1e-9));
      expect(vp.offsetY, closeTo(0.0, 1e-9));
    });

    test('zoomedAt bottom-right pins the bottom-right corner', () {
      final vp = ChartViewport.reset.zoomedAt(1, 1, 2);
      expect(vp.offsetX, closeTo(0.5, 1e-9));
      expect(vp.offsetY, closeTo(0.5, 1e-9));
    });

    test('anchor invariant: the data point under the focal stays fixed', () {
      const cases = [
        [0.3, 0.7, 2.0],
        [0.2, 0.5, 3.0],
        [0.6, 0.4, 1.5],
      ];
      for (final c in cases) {
        const start = ChartViewport(zoom: 2, offsetX: 0.25, offsetY: 0.25);
        final before = _dataUnderFocal(start.offsetX, start.zoom, c[0]);
        final after = start.zoomedAt(c[0], c[1], c[2]);
        final now = _dataUnderFocal(after.offsetX, after.zoom, c[0]);
        expect(now, closeTo(before, 1e-9), reason: 'case $c');
      }
    });

    test('centredOn puts a point mid-window at the same zoom, and clamps', () {
      const vp = ChartViewport(
        zoom: 4,
        offsetX: 0.1,
        offsetY: 0.2,
        zoomLimit: 20,
      );
      final mid = vp.centredOn(0.5, 0.6);
      expect(mid.offsetX, closeTo(0.375, 1e-9));
      expect(mid.offsetY, closeTo(0.475, 1e-9));
      expect((mid.zoom, mid.zoomLimit), (4, 20));

      final corner = vp.centredOn(1, 0);
      expect(corner.offsetX, closeTo(0.75, 1e-9));
      expect(corner.offsetY, 0.0);
      expect(
        ChartViewport.reset
            .centredOn(0.9, 0.9)
            .sameWindowAs(ChartViewport.reset),
        isTrue,
      );
    });

    test('pannedBy clamps to [0, 1 - 1/zoom]', () {
      const vp = ChartViewport(zoom: 2, offsetX: 0.25, offsetY: 0.25);
      final left = vp.pannedBy(-1, -1);
      expect(left.offsetX, 0.0);
      expect(left.offsetY, 0.0);
      final right = vp.pannedBy(1, 1);
      expect(right.offsetX, closeTo(0.5, 1e-9)); // maxOff = 1 - 1/2
      expect(right.offsetY, closeTo(0.5, 1e-9));
    });

    test('zoom clamps to [minZoom, maxZoom] and is a no-op at the rail', () {
      // Zooming out from reset cannot go below 1.0 -> unchanged instance.
      final out = ChartViewport.reset.zoomedAt(0.5, 0.5, 0.5);
      expect(out.zoom, 1.0);
      expect(out.offsetX, 0.0);
      // At max zoom, zooming further in is a no-op.
      const atMax = ChartViewport(zoom: 10, offsetX: 0.4, offsetY: 0.4);
      final stillMax = atMax.zoomedAt(0.5, 0.5, 2);
      expect(stillMax.zoom, 10.0);
      expect(stillMax.offsetX, 0.4);
    });

    test('zoom in then out at the same focal round-trips to the origin', () {
      final there = ChartViewport.reset.zoomedAt(0.3, 0.7, 2);
      final back = there.zoomedAt(0.3, 0.7, 0.5);
      expect(back.zoom, closeTo(1.0, 1e-9));
      expect(back.offsetX, closeTo(0.0, 1e-9));
      expect(back.offsetY, closeTo(0.0, 1e-9));
    });
  });

  group('chartFocalFraction', () {
    const box = Size(200, 100);
    const insets = (left: 40.0, right: 10.0, top: 0.0, bottom: 24.0);
    // plotW = 200-40-10 = 150 ; plotH = 100-0-24 = 76

    test('left/top gutter maps to 0', () {
      final f = chartFocalFraction(
        const Offset(40, 0),
        box,
        left: insets.left,
        right: insets.right,
        top: insets.top,
        bottom: insets.bottom,
      );
      expect(f.fx, closeTo(0.0, 1e-9));
      expect(f.fy, closeTo(0.0, 1e-9));
    });

    test('right/bottom plot edge maps to 1', () {
      final f = chartFocalFraction(
        const Offset(190, 76),
        box,
        left: insets.left,
        right: insets.right,
        top: insets.top,
        bottom: insets.bottom,
      );
      expect(f.fx, closeTo(1.0, 1e-9));
      expect(f.fy, closeTo(1.0, 1e-9));
    });

    test('mid plot maps to the expected fraction', () {
      final f = chartFocalFraction(
        const Offset(115, 38),
        box,
        left: insets.left,
        right: insets.right,
        top: insets.top,
        bottom: insets.bottom,
      );
      expect(f.fx, closeTo(0.5, 1e-9)); // (115-40)/150
      expect(f.fy, closeTo(0.5, 1e-9)); // (38-0)/76
    });

    test('positions outside the plot clamp to [0,1]', () {
      final lo = chartFocalFraction(
        const Offset(0, -50),
        box,
        left: insets.left,
        right: insets.right,
        top: insets.top,
        bottom: insets.bottom,
      );
      expect(lo.fx, 0.0);
      expect(lo.fy, 0.0);
      final hi = chartFocalFraction(
        const Offset(500, 500),
        box,
        left: insets.left,
        right: insets.right,
        top: insets.top,
        bottom: insets.bottom,
      );
      expect(hi.fx, 1.0);
      expect(hi.fy, 1.0);
    });
  });

  group('chartPlotContains', () {
    const box = Size(200, 100);
    const insets = (left: 40.0, right: 10.0, top: 2.0, bottom: 24.0);
    // Plot rect: x 40..190, y 2..76.

    bool contains(Offset at) => chartPlotContains(
      at,
      box,
      left: insets.left,
      right: insets.right,
      top: insets.top,
      bottom: insets.bottom,
    );

    test('a point inside the plot rect is contained', () {
      expect(contains(const Offset(115, 38)), isTrue);
    });

    test('the plot edges are contained', () {
      expect(contains(const Offset(40, 2)), isTrue);
      expect(contains(const Offset(190, 76)), isTrue);
    });

    test('the axis gutters are not contained', () {
      expect(contains(const Offset(20, 38)), isFalse, reason: 'left axis');
      expect(contains(const Offset(195, 38)), isFalse, reason: 'right axis');
      expect(contains(const Offset(115, 90)), isFalse, reason: 'bottom axis');
      expect(contains(const Offset(115, 1)), isFalse, reason: 'top border');
    });
  });

  group('chartDragIntent', () {
    test('two or more pointers always zoom+pan', () {
      for (final k in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
        for (final zoomed in [false, true]) {
          expect(
            chartDragIntent(kind: k, pointerCount: 2, isZoomed: zoomed),
            ChartDragIntent.zoomPan,
          );
        }
      }
    });

    test('single mouse/trackpad pointer pans regardless of zoom', () {
      for (final zoomed in [false, true]) {
        expect(
          chartDragIntent(
            kind: PointerDeviceKind.mouse,
            pointerCount: 1,
            isZoomed: zoomed,
          ),
          ChartDragIntent.pan,
        );
        expect(
          chartDragIntent(
            kind: PointerDeviceKind.trackpad,
            pointerCount: 1,
            isZoomed: zoomed,
          ),
          ChartDragIntent.pan,
        );
      }
    });

    test('single touch pointer scrubs at zoom 1', () {
      expect(
        chartDragIntent(
          kind: PointerDeviceKind.touch,
          pointerCount: 1,
          isZoomed: false,
        ),
        ChartDragIntent.scrub,
      );
    });

    test('single touch pointer pans when zoomed', () {
      expect(
        chartDragIntent(
          kind: PointerDeviceKind.touch,
          pointerCount: 1,
          isZoomed: true,
        ),
        ChartDragIntent.pan,
      );
    });
  });

  group('trackpad scroll maps to a cursor-anchored zoom factor', () {
    // The chart applies pow(2, trackpadScrollZoomDelta(dy)) as the zoom factor.
    test('scroll down produces a >1 factor (zoom in)', () {
      final factor = math.pow(2, trackpadScrollZoomDelta(100)).toDouble();
      expect(factor, greaterThan(1.0));
      final vp = const ChartViewport().zoomedAt(0.5, 0.5, factor);
      expect(vp.zoom, greaterThan(1.0));
    });

    test('scroll up produces a <1 factor and is a no-op at the min rail', () {
      final factor = math.pow(2, trackpadScrollZoomDelta(-100)).toDouble();
      expect(factor, lessThan(1.0));
      final vp = const ChartViewport().zoomedAt(0.5, 0.5, factor);
      expect(vp.zoom, ChartViewport.minZoom);
    });
  });

  group('window helpers', () {
    test('forWindow maps a fraction window to zoom and offset', () {
      final vp = ChartViewport.forWindow(0.25, 0.75);
      expect(vp.zoom, closeTo(2, 1e-9));
      expect(vp.windowStart, closeTo(0.25, 1e-9));
      expect(vp.windowEnd, closeTo(0.75, 1e-9));
    });

    test('sameWindowAs compares the window, not the zoom limit', () {
      const vp = ChartViewport(zoom: 2, offsetX: 0.25);
      expect(vp.sameWindowAs(vp.pannedBy(0, 0)), isTrue);
      expect(vp.sameWindowAs(vp.withZoomLimit(40)), isTrue);
      expect(vp.sameWindowAs(vp.pannedBy(0.1, 0)), isFalse);
      expect(vp.sameWindowAs(vp.zoomedAt(0.5, 0, 1.5)), isFalse);
    });

    test('forWindow of the full range is unzoomed', () {
      final vp = ChartViewport.forWindow(0, 1);
      expect(vp.isZoomed, isFalse);
      expect(vp.windowStart, 0);
    });

    test('forWindow narrower than the limit widens to the limit', () {
      final vp = ChartViewport.forWindow(0.5, 0.501, zoomLimit: 20);
      expect(vp.zoom, closeTo(20, 1e-9));
    });

    test('forWindow ending at 1 keeps its end when widened', () {
      final vp = ChartViewport.forWindow(0.999, 1, zoomLimit: 10);
      expect(vp.windowEnd, closeTo(1, 1e-9));
      expect(vp.windowStart, closeTo(0.9, 1e-9));
    });

    test(
      'a raised zoom limit is honoured by zoomedAt and kept by pannedBy',
      () {
        final vp = const ChartViewport(zoomLimit: 40).zoomedAt(0.5, 0, 30);
        expect(vp.zoom, closeTo(30, 1e-9));
        expect(vp.pannedBy(0.01, 0).zoomLimit, 40);
      },
    );

    test('the default limit is unchanged for existing callers', () {
      final vp = ChartViewport.reset.zoomedAt(0.5, 0, 100);
      expect(vp.zoom, ChartViewport.maxZoom);
    });

    test('withZoomLimit clamps a zoom above the new limit', () {
      final vp = ChartViewport.forWindow(
        0.5,
        0.52,
        zoomLimit: 50,
      ).withZoomLimit(10);
      expect(vp.zoom, 10);
      expect(vp.zoomLimit, 10);
    });
  });

  // The pinned profile zooms its copy of the chart out as the page scrolls,
  // from the full card's window to the whole dive (#4423).
  group('lerp', () {
    const zoomed = ChartViewport(zoom: 5, offsetX: 0.4, offsetY: 0.3);

    test('runs from one window to the other', () {
      expect(
        ChartViewport.lerp(zoomed, ChartViewport.reset, 0).sameWindowAs(zoomed),
        isTrue,
      );
      expect(
        ChartViewport.lerp(
          zoomed,
          ChartViewport.reset,
          1,
        ).sameWindowAs(ChartViewport.reset),
        isTrue,
      );
    });

    test('moves both window edges steadily', () {
      final half = ChartViewport.lerp(zoomed, ChartViewport.reset, 0.5);
      // 0.4..0.6 widening to 0..1: halfway is 0.2..0.8.
      expect(half.windowStart, closeTo(0.2, 1e-9));
      expect(half.windowEnd, closeTo(0.8, 1e-9));
      expect(half.offsetY, closeTo(0.15, 1e-9));
    });

    test('keeps the first window\'s zoom limit', () {
      const deep = ChartViewport(zoom: 20, offsetX: 0.5, zoomLimit: 40);
      expect(ChartViewport.lerp(deep, ChartViewport.reset, 0.5).zoomLimit, 40);
    });

    test('interpolates the depth edges on their own', () {
      final half = ChartViewport.lerp(
        const ChartViewport(zoom: 2, zoomY: 1),
        const ChartViewport(zoom: 2, zoomY: 2),
        0.5,
      );
      expect(half.visibleHeight, closeTo(0.75, 1e-9));
      expect(half.visibleWidth, closeTo(0.5, 1e-9));
    });
  });

  // Time-only zoom on the dive profile (#5069): depth has its own factor.
  group('depth zoom', () {
    test('zoomY defaults to zoom', () {
      const vp = ChartViewport(zoom: 3);
      expect(vp.zoomY, 3);
      expect(vp.visibleHeight, closeTo(1 / 3, 1e-12));
    });

    test('a time-only zoom leaves depth untouched', () {
      final vp = ChartViewport.reset.zoomedAt(0.5, 0.5, 2, timeOnly: true);
      expect(vp.zoom, 2);
      expect(vp.zoomY, 1);
      expect(vp.offsetY, 0);
      expect(vp.visibleHeight, 1);
    });

    test('a time-only zoom keeps the time anchor', () {
      final vp = ChartViewport.reset.zoomedAt(0.25, 0.9, 4, timeOnly: true);
      expect(vp.offsetX + 0.25 / 4, closeTo(0.25, 1e-12));
      expect(vp.offsetY, 0);
    });

    test('a both-axes zoom scales each factor on its own', () {
      final once = const ChartViewport(zoom: 4, zoomY: 1).zoomedAt(0.5, 0.5, 2);
      expect(once.zoom, 8);
      expect(once.zoomY, 2);
      final twice = once.zoomedAt(0.5, 0.5, 2);
      expect(twice.zoom, ChartViewport.maxZoom);
      expect(twice.zoomY, 4);
    });

    test('a both-axes zoom never takes depth past time', () {
      final random = math.Random(5069);
      var vp = const ChartViewport(zoom: 5, zoomY: 1);
      for (var i = 0; i < 30; i++) {
        vp = vp.zoomedAt(0.5, 0.5, 0.5 + random.nextDouble() * 1.5);
        expect(vp.zoomY, lessThanOrEqualTo(vp.zoom + 1e-9));
      }
    });

    test('a vertical pan does nothing at full depth', () {
      final vp = const ChartViewport(zoom: 3, zoomY: 1).pannedBy(0.1, 0.3);
      expect(vp.offsetY, 0);
      expect(vp.offsetX, closeTo(0.1, 1e-12));
    });

    test('withFullDepth keeps the time window', () {
      final vp = const ChartViewport(
        zoom: 3,
        offsetX: 0.4,
        offsetY: 0.5,
      ).withFullDepth();
      expect(vp.zoom, 3);
      expect(vp.offsetX, 0.4);
      expect(vp.zoomY, 1);
      expect(vp.offsetY, 0);
    });

    test('sameWindowAs sees the depth zoom', () {
      expect(
        const ChartViewport(
          zoom: 2,
        ).sameWindowAs(const ChartViewport(zoom: 2, zoomY: 1)),
        isFalse,
      );
    });

    test('isZoomed when only depth is zoomed', () {
      expect(const ChartViewport(zoom: 1, zoomY: 2).isZoomed, isTrue);
    });
  });
}
