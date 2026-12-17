import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';

/// Builds a one-dive UDDF whose waypoints are `(divetime, kelvin?)` pairs.
///
/// A null kelvin omits `<temperature>`, the way dive computers (and the
/// Subsurface UDDF export) delta-encode temperature: a reading appears only
/// when it changes.
String _uddf(List<(int, double?)> waypoints) {
  final samples = waypoints
      .map((w) {
        final temp = w.$2 == null
            ? ''
            : '\n            <temperature>${w.$2}</temperature>';
        return '''
          <waypoint>
            <depth>20.0</depth>
            <divetime>${w.$1}</divetime>$temp
          </waypoint>''';
      })
      .join('\n');
  return '''<uddf version="3.2.1">
  <profiledata>
    <repetitiongroup id="rg">
      <dive id="d1">
        <informationbeforedive>
          <datetime>2026-11-01T10:00:00</datetime>
        </informationbeforedive>
        <samples>
$samples
        </samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>''';
}

Future<List<double?>> _temperatures(String uddf) async {
  final result = await UddfFullImportService().importAllDataFromUddf(uddf);
  final profile = result.dives.single['profile'] as List<Map<String, dynamic>>;
  return profile.map((p) => p['temperature'] as double?).toList();
}

void main() {
  group('UDDF import temperature (issue #5585)', () {
    test('holds each reading until the next one instead of ramping', () async {
      // 36 C at 22:00, unchanged for ten minutes, then 35 C at 32:00.
      final temps = await _temperatures(
        _uddf([
          (1320, 309.15),
          (1380, null),
          (1620, null),
          (1900, null),
          (1920, 308.15),
          (1980, null),
        ]),
      );

      expect(temps, hasLength(6));
      for (final t in temps.take(4)) {
        expect(t, closeTo(36.0, 1e-9));
      }
      expect(temps[4], closeTo(35.0, 1e-9));
      expect(temps[5], closeTo(35.0, 1e-9));
    });

    test('back-fills the samples before the first reading', () async {
      final temps = await _temperatures(
        _uddf([(0, null), (10, null), (20, 300.15), (30, null), (40, 299.15)]),
      );

      expect(temps[0], closeTo(27.0, 1e-9));
      expect(temps[1], closeTo(27.0, 1e-9));
      expect(temps[2], closeTo(27.0, 1e-9));
      expect(temps[3], closeTo(27.0, 1e-9));
      expect(temps[4], closeTo(26.0, 1e-9));
    });

    test('holds the last valid reading across a rejected one', () async {
      // 333.15 K is 60 C, outside the -2 to 40 C range the importer accepts.
      final temps = await _temperatures(
        _uddf([(0, 298.15), (10, 333.15), (20, null), (30, 297.15)]),
      );

      expect(temps[0], closeTo(25.0, 1e-9));
      expect(temps[1], closeTo(25.0, 1e-9));
      expect(temps[2], closeTo(25.0, 1e-9));
      expect(temps[3], closeTo(24.0, 1e-9));
    });

    test('fills every sample from a single reading', () async {
      final temps = await _temperatures(
        _uddf([(0, null), (10, 295.15), (20, null)]),
      );

      for (final t in temps) {
        expect(t, closeTo(22.0, 1e-9));
      }
    });

    test(
      'leaves the profile without temperature when none is recorded',
      () async {
        final temps = await _temperatures(_uddf([(0, null), (10, null)]));

        expect(temps, [null, null]);
      },
    );
  });
}
