@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/pdf_templates/pdf_stamp_placement.dart';

/// Where a dive's stamp lands, in JavaScript, where a number holds integers
/// exactly only up to 2^53. FNV-1a's `hash * 16777619` reaches about 2^56,
/// so a plain multiply printed a dive's stamp in a different spot on the web
/// than in every native build. The native half of this pin is in
/// test/core/services/pdf_templates/pdf_stamp_placement_test.dart.
void main() {
  test('a dive is stamped where a native build stamps it', () {
    final placement = StampPlacement.forDive('a1');

    expect(placement.dx, closeTo(-1.457, 0.001));
    expect(placement.dy, closeTo(3.314, 0.001));
    expect(placement.tilt, closeTo(-2.210, 0.001));
  });
}
