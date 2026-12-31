import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/shared_window_rmv.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

void main() {
  const whole = <TankUsageWindow>[(start: 0, end: 5100)];

  CylinderSac cylinder(
    String id, {
    double? sacRate = 0.7,
    double? volume = 11.1,
    List<TankUsageWindow> windows = whole,
    bool fromRecordedDuration = false,
    TankRole role = TankRole.sidemountLeft,
  }) => CylinderSac(
    tankId: id,
    gasMix: const GasMix(o2: 33),
    role: role,
    tankVolume: volume,
    sacRate: sacRate,
    usageWindows: windows,
    usageFromRecordedDuration: fromRecordedDuration,
  );

  test('a sidemount pair on one window reads the pair\'s rate (#5810)', () {
    final right = cylinder('r', sacRate: 0.73, role: TankRole.sidemountRight);
    final left = cylinder('l', sacRate: 0.6);

    final total = sharedWindowRmv(right, [right, left]);

    expect(total, closeTo((0.73 + 0.6) * 11.1, 1e-9));
    expect(sharedWindowRmv(left, [right, left]), total);
  });

  test('a cylinder breathed on its own has no shared rate', () {
    final back = cylinder('b', windows: const [(start: 0, end: 3000)]);
    final deco = cylinder('d', windows: const [(start: 3000, end: 5100)]);

    expect(sharedWindowRmv(back, [back, deco]), isNull);
    expect(sharedWindowRmv(back, [back]), isNull);
  });

  test('a window only a recorded duration gives shares nothing', () {
    final back = cylinder('b', role: TankRole.backGas);
    final stage = cylinder('s', fromRecordedDuration: true);

    expect(sharedWindowRmv(back, [back, stage]), isNull);
    expect(sharedWindowRmv(stage, [back, stage]), isNull);
  });

  test('a partner of unknown size leaves the total unknown', () {
    final right = cylinder('r', role: TankRole.sidemountRight);
    final left = cylinder('l', volume: null);

    expect(sharedWindowRmv(right, [right, left]), isNull);
  });

  test('a cylinder with no rate has no shared rate', () {
    final right = cylinder('r', sacRate: null);
    final left = cylinder('l');

    expect(sharedWindowRmv(right, [right, left]), isNull);
  });
}
