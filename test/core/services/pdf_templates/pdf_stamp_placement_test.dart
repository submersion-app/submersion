import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:submersion/core/services/pdf_templates/pdf_shared_components.dart';
import 'package:submersion/core/services/pdf_templates/pdf_stamp.dart';
import 'package:submersion/core/services/pdf_templates/pdf_stamp_placement.dart';

import '../../../helpers/pdf_text.dart';

/// A stamp pressed by hand never lands dead centre in its box, so each dive's
/// printed stamp is shifted a little (issue #6013).
void main() {
  final ids = [for (var i = 0; i < 300; i++) 'dive-$i'];

  test('the same dive always gets the same placement', () {
    final a = StampPlacement.forDive('7f3c2a10-dive');
    final b = StampPlacement.forDive('7f3c2a10-dive');

    expect(a.dx, b.dx);
    expect(a.dy, b.dy);
    expect(a.tilt, b.tilt);
  });

  test('a dive lands where it does on the web', () {
    // The same values as in
    // test/web/js_integers/stamp_placement_web_test.dart.
    final placement = StampPlacement.forDive('a1');

    expect(placement.dx, closeTo(-1.457, 0.001));
    expect(placement.dy, closeTo(3.314, 0.001));
    expect(placement.tilt, closeTo(-2.210, 0.001));
  });

  test('the shift stays within the maximum in both directions', () {
    for (final id in ids) {
      final p = StampPlacement.forDive(id);
      expect(p.dx.abs(), lessThanOrEqualTo(StampPlacement.maxShift));
      expect(p.dy.abs(), lessThanOrEqualTo(StampPlacement.maxShift));
    }
  });

  test('dives land in different spots, left and right, up and down', () {
    final placements = ids.map(StampPlacement.forDive).toList();

    expect(placements.map((p) => (p.dx, p.dy)).toSet().length, ids.length);
    expect(placements.any((p) => p.dx < 0), isTrue);
    expect(placements.any((p) => p.dx > 0), isTrue);
    expect(placements.any((p) => p.dy < 0), isTrue);
    expect(placements.any((p) => p.dy > 0), isTrue);
    expect(
      placements.map((p) => p.dx.abs()).reduce((a, b) => a > b ? a : b),
      greaterThan(StampPlacement.maxShift / 2),
      reason: 'the shift should use most of its range, not hug the centre',
    );
  });

  test('the tilt stays within a few degrees either way', () {
    for (final id in ids) {
      expect(
        StampPlacement.forDive(id).tilt.abs(),
        lessThanOrEqualTo(StampPlacement.maxTilt),
      );
    }
    expect(StampPlacement.maxTilt, inInclusiveRange(2, 6));
  });

  test('dives are tilted both ways, using most of the range', () {
    final tilts = ids.map((id) => StampPlacement.forDive(id).tilt).toList();

    expect(tilts.toSet().length, greaterThan(ids.length * 0.9));
    expect(tilts.any((t) => t < 0), isTrue);
    expect(tilts.any((t) => t > 0), isTrue);
    expect(
      tilts.map((t) => t.abs()).reduce((a, b) => a > b ? a : b),
      greaterThan(StampPlacement.maxTilt / 2),
    );
  });

  test('the tilt does not follow the shift', () {
    // Drawn from separate bits, so a stamp pushed right is not always
    // turned the same way.
    final placements = ids.map(StampPlacement.forDive).toList();
    final rightTurnedClockwise = placements
        .where((p) => p.dx > 0)
        .map((p) => p.tilt > 0)
        .toSet();
    expect(rightTurnedClockwise, {true, false});
  });

  test('the shift is small next to the 100 pt box', () {
    expect(StampPlacement.maxShift, inInclusiveRange(3, 8));
  });

  group('the Official Stamp box', () {
    const stamp =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
        '<path d="M0 0L20 0L20 20L0 20Z" fill="#2a3f9c"/></svg>';

    Future<List<String>> draw(StampPlacement placement) async {
      final doc = pw.Document()
        ..addPage(
          pw.Page(
            build: (_) => PdfSharedComponents.buildStampArea(
              label: 'Official Stamp',
              stamp: PdfStamp.tryParse(stamp),
              placement: placement,
            ),
          ),
        );
      return pdfContentStreams(await doc.save()).toList();
    }

    test('draws a tilt on its own, without any shift', () async {
      final straight = await draw(StampPlacement.centred);
      final tilted = await draw(const StampPlacement(0, 0, 3));

      expect(tilted, isNot(straight));
    });

    test('a negative tilt draws differently from a positive one', () async {
      final clockwise = await draw(const StampPlacement(0, 0, 3));
      final counter = await draw(const StampPlacement(0, 0, -3));

      expect(clockwise, isNot(counter));
    });
  });

  group('the whole stamp stays inside its box', () {
    const boxSide = 100.0, borderWidth = 1.5;

    /// The corners of a [width] x [height] stamp as printed at [placement],
    /// in points on the page.
    Future<List<(double, double)>> corners(
      StampPlacement placement, {
      required double width,
      required double height,
    }) async {
      final doc = pw.Document()
        ..addPage(
          pw.Page(
            build: (_) => PdfSharedComponents.buildStampArea(
              label: 'Official Stamp',
              stamp: PdfStamp.tryParse(
                '<svg xmlns="http://www.w3.org/2000/svg" '
                'viewBox="0 0 $width $height"><path d="M0 0L$width 0'
                'L$width ${height}L0 ${height}Z" fill="#2a3f9c"/></svg>',
              ),
              placement: placement,
            ),
          ),
        );
      final m = pdfFormMatrices(await doc.save()).single;
      // The form is a square of 1000 with the stamp fitted and centred in it.
      final long = math.max(width, height);
      final halfW = 500 * width / long, halfH = 500 * height / long;
      return [
        for (final (x, y) in [
          (500 - halfW, 500 - halfH),
          (500 + halfW, 500 - halfH),
          (500 + halfW, 500 + halfH),
          (500 - halfW, 500 + halfH),
        ])
          (m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]),
      ];
    }

    for (final (shape, width, height) in [
      ('square', 20.0, 20.0),
      ('wide', 60.0, 20.0),
      ('tall', 20.0, 60.0),
    ]) {
      test('a $shape one, at the furthest shift and tilt', () async {
        final straight = await corners(
          StampPlacement.centred,
          width: width,
          height: height,
        );
        // Drawn straight and centred, so its middle is the box's.
        final boxX = (straight[0].$1 + straight[2].$1) / 2;
        final boxY = (straight[0].$2 + straight[2].$2) / 2;

        const shift = StampPlacement.maxShift, tilt = StampPlacement.maxTilt;
        var furthest = 0.0;
        for (final placement in const [
          StampPlacement(shift, shift, tilt),
          StampPlacement(shift, -shift, -tilt),
          StampPlacement(-shift, shift, -tilt),
          StampPlacement(-shift, -shift, tilt),
        ]) {
          for (final (x, y) in await corners(
            placement,
            width: width,
            height: height,
          )) {
            furthest = math.max(furthest, (x - boxX).abs());
            furthest = math.max(furthest, (y - boxY).abs());
          }
        }

        expect(furthest, lessThanOrEqualTo(boxSide / 2 - borderWidth + 0.01));
        // And no smaller than that asks for.
        expect(furthest, greaterThan(boxSide / 2 - borderWidth - 0.5));
      });
    }
  });

  test('centred is no shift at all', () {
    expect(StampPlacement.centred.dx, 0);
    expect(StampPlacement.centred.dy, 0);
    expect(StampPlacement.centred.tilt, 0);
  });
}
