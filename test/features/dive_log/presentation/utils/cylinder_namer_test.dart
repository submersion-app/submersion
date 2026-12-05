import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/utils/cylinder_namer.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const units = UnitFormatter(AppSettings());

  CylinderNamer namer(
    List<DiveTank> tanks, {
    List<String> transmitterLabels = const [],
  }) => CylinderNamer(
    l10n: l10n,
    units: units,
    tanks: tanks,
    transmitterLabels: transmitterLabels,
  );

  test('a cylinder the diver named goes by its name', () {
    const tank = DiveTank(id: 'a', name: ' Left ', presetName: 'al80');
    expect(namer([tank]).title(tank), 'Left');
  });

  test('an unnamed cylinder goes by its preset, then its volume', () {
    const preset = DiveTank(id: 'a', presetName: 'al80');
    const volume = DiveTank(id: 'b', volume: 3, order: 1);
    final n = namer([preset, volume]);
    expect(n.title(preset), 'AL80');
    expect(n.title(volume), '3 L');
  });

  test('a cylinder with no name or size goes by its number in dive order', () {
    const first = DiveTank(id: 'a', presetName: 'al80');
    const second = DiveTank(id: 'b', order: 1);
    const third = DiveTank(id: 'c', order: 2);
    // Listed out of order: the number is the cylinder's own place.
    final n = namer([third, first, second]);
    expect(n.title(third), 'Cylinder 3');
    expect(n.title(second), 'Cylinder 2');
  });

  test('an unnamed Avelo Hydrotank goes by its role (#4657)', () {
    const hydrotank = DiveTank(
      id: 'h',
      role: TankRole.hydrotank,
      presetName: 'al80',
    );
    expect(namer([hydrotank]).title(hydrotank), 'Hydrotank');
  });

  test('a named Hydrotank keeps its name', () {
    const named = DiveTank(id: 'h', name: 'Avelo', role: TankRole.hydrotank);
    expect(namer([named]).titleWithGas(named), 'Avelo (Air)');
  });

  test('a name that is only a transmitter label is not a name', () {
    const tank = DiveTank(id: 'a', name: 'Swift GPS', presetName: 'al80');
    final n = namer([tank], transmitterLabels: ['swift gps', '']);
    expect(n.name(tank), isNull);
    expect(n.title(tank), 'AL80');
  });

  test('titleWithGas adds the gas', () {
    const tank = DiveTank(id: 'a', presetName: 'al80', gasMix: GasMix(o2: 32));
    expect(namer([tank]).titleWithGas(tank), 'AL80 (EAN32)');
  });

  test('titleById names a cylinder the dive holds, and no other', () {
    final n = namer(const [DiveTank(id: 'a', presetName: 'al80')]);
    expect(n.titleById('a'), 'AL80');
    expect(n.titleById('x'), isNull);
  });
}
