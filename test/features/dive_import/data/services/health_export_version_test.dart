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

  test('the next version is a later one to Apple Health', () {
    // Health keeps a version as a double. Every counter, now and in 2116.
    for (final at in [DateTime.utc(2026, 12, 30), DateTime.utc(2116, 6)]) {
      final base = healthExportRowVersion(updatedAt: at.millisecondsSinceEpoch);
      for (var counter = 0; counter < 1024; counter += 31) {
        final version = base + counter;
        expect(
          nextHealthExportVersion(version).toDouble(),
          greaterThan(version.toDouble()),
        );
      }
    }
  });
}
