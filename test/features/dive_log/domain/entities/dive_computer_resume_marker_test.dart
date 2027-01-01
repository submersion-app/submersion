import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

// Issue #5820: a backend that hands over no fingerprint (Suunto Solution)
// left an empty string as the saved marker, which every reader took for a
// real one, so the first-sync cutoff was never offered or sent again.
void main() {
  DiveComputer computer(String? marker) => DiveComputer(
    id: 'c1',
    name: 'Computer',
    lastDiveFingerprint: marker,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('a saved fingerprint is a resume marker', () {
    expect(computer('1a0c101131').resumeMarker, '1a0c101131');
  });

  test('no fingerprint is no resume marker', () {
    expect(computer(null).resumeMarker, isNull);
  });

  test('an empty fingerprint is no resume marker', () {
    expect(computer('').resumeMarker, isNull);
  });
}
