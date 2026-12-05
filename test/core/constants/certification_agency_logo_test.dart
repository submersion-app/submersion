import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';

/// Each built-in agency ships a logo (issue #5349), so a missing file is
/// caught here rather than as a broken image in the app.
void main() {
  test('every built-in agency except other has a logo file', () {
    for (final agency in CertificationAgency.values) {
      if (agency == CertificationAgency.other) continue;
      final asset = agency.logoAsset;
      expect(asset, 'assets/certification_agencies/${agency.name}.png');
      final file = File(p.joinAll(asset!.split('/')));
      expect(file.existsSync(), isTrue, reason: '$asset is missing');
    }
  });

  test('other has no logo', () {
    expect(CertificationAgency.other.logoAsset, isNull);
  });
}
