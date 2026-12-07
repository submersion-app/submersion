import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';

void main() {
  test('reads the HLC as physical time and counter', () {
    final hlc = const Hlc(1717236000000, 7, 'node-a').toString();

    expect(
      healthExportRowVersion(hlc: hlc, updatedAt: 1),
      1717236000000 * 1000000 + 7,
    );
  });

  test('orders a later HLC higher whatever updated_at says', () {
    final earlier = healthExportRowVersion(
      hlc: const Hlc(1000, 3, 'a').toString(),
      updatedAt: 9000,
    );
    final later = healthExportRowVersion(
      hlc: const Hlc(1000, 4, 'b').toString(),
      updatedAt: 500,
    );

    expect(later, greaterThan(earlier));
  });

  test('falls back to updated_at on the same scale', () {
    expect(healthExportRowVersion(hlc: null, updatedAt: 4242), 4242000000);
    expect(healthExportRowVersion(hlc: 'garbage', updatedAt: 1), 1000000);
  });
}
