import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/sequential_tank_merge.dart';

/// Joining a split dive never folds a surface supply hose into a cylinder of
/// the same mix, or a cylinder into the hose (issue #5753).
void main() {
  var n = 0;
  String id() => 'm${n++}';

  Dive half(String diveId, List<DiveTank> tanks, int hour) =>
      Dive(id: diveId, dateTime: DateTime.utc(2026, 1, 1, hour), tanks: tanks);

  const hose = DiveTank(
    id: 'hose',
    gasMix: GasMix(o2: 21),
    role: TankRole.surfaceSupply,
  );
  const back = DiveTank(
    id: 'back',
    gasMix: GasMix(o2: 21),
    startPressure: 180,
    endPressure: 100,
  );

  test('a hose and an air cylinder stay two rows, either way round', () {
    final hoseFirst = mergeSequentialTanks([
      half('d1', const [hose], 10),
      half('d2', const [back], 11),
    ], idGenerator: id);
    expect(hoseFirst.tanks, hasLength(2));

    final cylinderFirst = mergeSequentialTanks([
      half('d1', const [back], 10),
      half('d2', const [hose], 11),
    ], idGenerator: id);
    expect(cylinderFirst.tanks, hasLength(2));
    expect(
      cylinderFirst.tanks.map((t) => t.role),
      contains(TankRole.surfaceSupply),
    );
  });

  test('the same hose in both halves is one row', () {
    final merged = mergeSequentialTanks([
      half('d1', const [hose], 10),
      half('d2', [hose.copyWith(id: 'hose2')], 11),
    ], idGenerator: id);
    expect(merged.tanks.single.role, TankRole.surfaceSupply);
  });
}
