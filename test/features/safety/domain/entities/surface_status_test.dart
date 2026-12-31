import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

void main() {
  final end = DateTime.utc(2026, 12, 23, 19, 20);
  final until = end.add(const Duration(hours: 24));
  final status = SurfaceStatus(
    lastDiveEnd: end,
    noFly: NoFlyStatus(
      until: until,
      category: NoFlyCategory.deco,
      interval: const Duration(hours: 24),
    ),
  );
  const second = Duration(seconds: 1);

  test('is no-fly until the deadline, and clear at it', () {
    expect(status.phaseAt(until.subtract(second)), SurfacePhase.noFly);
    expect(status.phaseAt(until), SurfacePhase.clear);
  });

  test('is over 48 h after the last dive', () {
    final edge = end.add(const Duration(hours: 48));

    expect(status.phaseAt(edge.subtract(second)), SurfacePhase.clear);
    expect(status.phaseAt(edge), SurfacePhase.none);
  });

  test('a dive in progress comes before the last one', () {
    final diving = status.copyWith(inWaterSince: () => end);

    expect(diving.phaseAt(end), SurfacePhase.inWater);
  });

  test('empty is no phase at all', () {
    expect(SurfaceStatus.empty.phaseAt(end), SurfacePhase.none);
  });

  test('two reads of the same dives are equal', () {
    final again = SurfaceStatus(
      lastDiveEnd: end,
      noFly: NoFlyStatus(
        until: until,
        category: NoFlyCategory.deco,
        interval: const Duration(hours: 24),
      ),
    );

    expect(again, status);
    expect(status.copyWith(noFly: () => null), isNot(status));
  });
}
