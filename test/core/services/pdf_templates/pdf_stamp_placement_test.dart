import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/pdf_templates/pdf_stamp_placement.dart';

/// A stamp pressed by hand never lands dead centre in its box, so each dive's
/// printed stamp is shifted a little (issue #6013).
void main() {
  final ids = [for (var i = 0; i < 300; i++) 'dive-$i'];

  test('the same dive always gets the same placement', () {
    final a = StampPlacement.forDive('7f3c2a10-dive');
    final b = StampPlacement.forDive('7f3c2a10-dive');

    expect(a.dx, b.dx);
    expect(a.dy, b.dy);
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

  test('the shift is small next to the 100 pt box', () {
    expect(StampPlacement.maxShift, inInclusiveRange(3, 8));
  });

  test('centred is no shift at all', () {
    expect(StampPlacement.centred.dx, 0);
    expect(StampPlacement.centred.dy, 0);
  });
}
