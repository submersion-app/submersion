import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_geometry.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_painter.dart';

void main() {
  final geometry = SiteProfileOverlayGeometry.of({
    'a': const [
      DiveProfilePoint(timestamp: 0, depth: 0),
      DiveProfilePoint(timestamp: 600, depth: 18),
      DiveProfilePoint(timestamp: 1800, depth: 0),
    ],
  });

  void paint(CustomPainter painter) {
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), const Size(300, 150));
    recorder.endRecording().dispose();
  }

  group('bandAlphaFor', () {
    test('one line is drawn at 0.6', () {
      expect(bandAlphaFor(1), 0.6);
    });

    test('falls as lines pile up, never below 0.08', () {
      var previous = bandAlphaFor(1);
      for (var count = 2; count <= 400; count++) {
        final alpha = bandAlphaFor(count);
        expect(alpha, lessThanOrEqualTo(previous));
        expect(alpha, greaterThanOrEqualTo(0.08));
        previous = alpha;
      }
    });
  });

  group('SiteProfileBandPainter', () {
    test('repaints only when its inputs change', () {
      final painter = SiteProfileBandPainter(
        geometry: geometry,
        color: Colors.grey,
      );

      expect(
        painter.shouldRepaint(
          SiteProfileBandPainter(geometry: geometry, color: Colors.grey),
        ),
        isFalse,
      );
      expect(
        painter.shouldRepaint(
          SiteProfileBandPainter(geometry: geometry, color: Colors.blue),
        ),
        isTrue,
      );
    });

    test('paints an empty set without throwing', () {
      paint(
        SiteProfileBandPainter(
          geometry: SiteProfileOverlayGeometry.of(const {}),
          color: Colors.grey,
        ),
      );
    });
  });

  group('SiteProfileHighlightPainter', () {
    test('paints an empty line without throwing', () {
      paint(
        SiteProfileHighlightPainter(
          geometry: geometry,
          line: const [],
          color: Colors.blue,
        ),
      );
    });

    test('repaints when the line changes', () {
      final line = geometry.lineOf('a');
      final painter = SiteProfileHighlightPainter(
        geometry: geometry,
        line: line,
        color: Colors.blue,
      );

      expect(
        painter.shouldRepaint(
          SiteProfileHighlightPainter(
            geometry: geometry,
            line: line,
            color: Colors.blue,
          ),
        ),
        isFalse,
      );
      expect(
        painter.shouldRepaint(
          SiteProfileHighlightPainter(
            geometry: geometry,
            line: const [],
            color: Colors.blue,
          ),
        ),
        isTrue,
      );
    });
  });
}
