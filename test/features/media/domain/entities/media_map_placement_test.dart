import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/media/domain/entities/media_map_placement.dart';

void main() {
  final placement = MediaMapPlacement(
    id: 'm1',
    takenAt: DateTime.utc(2025, 3, 10, 9),
    point: const LatLng(12.08, -68.28),
    diveIds: const {'d1'},
  );

  test('copyWith with no argument keeps every field', () {
    final copy = placement.copyWith();
    expect(copy.id, 'm1');
    expect(copy.takenAt, DateTime.utc(2025, 3, 10, 9));
    expect(copy.point, const LatLng(12.08, -68.28));
    expect(copy.diveIds, {'d1'});
  });

  test('copyWith replaces only the fields given', () {
    final copy = placement.copyWith(
      point: const LatLng(12.2, -68.4),
      diveIds: const {'d1', 'd2'},
    );
    expect(copy.id, 'm1');
    expect(copy.takenAt, placement.takenAt);
    expect(copy.point, const LatLng(12.2, -68.4));
    expect(copy.diveIds, {'d1', 'd2'});
  });
}
