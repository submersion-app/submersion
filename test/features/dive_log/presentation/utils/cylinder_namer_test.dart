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

  CylinderNamer namer(List<DiveTank> tanks) =>
      CylinderNamer(l10n: l10n, units: units, tanks: tanks);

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

  test('two unnamed cylinders of one size go by their numbers, so they '
      'never read the same', () {
    // A sidemount pair from a computer with no sidemount mode: back gas.
    const left = DiveTank(id: 'l', presetName: 'al80');
    const right = DiveTank(id: 'r', presetName: 'al80', order: 1);
    const deco = DiveTank(id: 'd', volume: 7, order: 2);
    final n = namer([left, right, deco]);
    expect(n.title(left), 'Cylinder 1');
    expect(n.title(right), 'Cylinder 2');
    expect(n.titleWithGas(right), 'Cylinder 2 (Air)');
    // A size no other cylinder goes by is still the title.
    expect(n.title(deco), '7 L');
    expect(n.size(left), 'AL80');
  });

  test('two hoses go by their role and number, never as cylinders', () {
    // A main and a standby umbilical (issue #5753).
    const main = DiveTank(id: 'm', role: TankRole.surfaceSupply);
    const standby = DiveTank(id: 's', role: TankRole.surfaceSupply, order: 1);
    final n = namer([main, standby]);
    expect(n.title(main), isNot(startsWith('Cylinder')));
    expect(n.title(main), startsWith('Surface Supply'));
    expect(n.title(standby), startsWith('Surface Supply'));
    expect(n.title(main), isNot(n.title(standby)));
  });

  test('a size another cylinder goes by as its own name is not used', () {
    const named = DiveTank(id: 'a', name: 'al80');
    const unnamed = DiveTank(id: 'b', presetName: 'al80', order: 1);
    expect(namer([named, unnamed]).title(unnamed), 'Cylinder 2');
  });

  test('a cylinder with no name or size goes by its place in the dive\'s '
      'list, as the Cylinders card numbers it', () {
    const first = DiveTank(id: 'a', presetName: 'al80');
    const second = DiveTank(id: 'b', order: 1);
    const third = DiveTank(id: 'c', order: 2);
    final n = namer([first, second, third]);
    expect(n.title(second), 'Cylinder 2');
    expect(n.title(third), 'Cylinder 3');
  });

  test('the numbers follow the gas order, whichever order the cylinders are '
      'given in (issue #5806)', () {
    const ean32 = DiveTank(id: 'a', presetName: 'al80', gasMix: GasMix(o2: 32));
    const air = DiveTank(id: 'b', presetName: 'al80', order: 1);
    for (final n in [
      namer([ean32, air]),
      namer([air, ean32]),
    ]) {
      expect(n.title(air), 'Cylinder 1');
      expect(n.title(ean32), 'Cylinder 2');
    }
  });

  test('an editor that holds its rows still numbers them as it lists them '
      '(issue #5806)', () {
    const ean32 = DiveTank(id: 'a', presetName: 'al80', gasMix: GasMix(o2: 32));
    const air = DiveTank(id: 'b', presetName: 'al80', order: 1);
    final n = CylinderNamer(
      l10n: l10n,
      units: units,
      tanks: const [ean32, air],
      asListed: true,
    );
    expect(n.title(ean32), 'Cylinder 1');
    expect(n.title(air), 'Cylinder 2');
  });

  test('a number title another cylinder goes by as its name takes the role, '
      'keeping the number', () {
    const named = DiveTank(id: 'a', name: 'Cylinder 2');
    const unnamed = DiveTank(id: 'b', order: 1);
    final n = namer([named, unnamed]);
    expect(n.title(named), 'Cylinder 2');
    expect(n.title(unnamed), 'Back Gas 2');
    expect(n.titleWithGas(unnamed), 'Back Gas 2 (Air)');
  });

  test('titleNamesRole tells a title that says the role', () {
    const named = DiveTank(id: 'a', name: 'Cylinder 2');
    const unnamed = DiveTank(id: 'b', order: 1);
    const deco = DiveTank(id: 'd', role: TankRole.deco, order: 2);
    const plain = DiveTank(id: 'p', order: 3);
    final n = namer([named, unnamed, deco, plain]);
    expect(n.titleNamesRole(unnamed), isTrue);
    expect(n.titleNamesRole(deco), isTrue);
    expect(n.titleNamesRole(plain), isFalse);
    expect(n.titleNamesRole(named), isFalse);
  });

  test('and its gas too when another cylinder goes by that as well', () {
    const first = DiveTank(id: 'a', name: 'Cylinder 2');
    const unnamed = DiveTank(id: 'b', order: 1);
    const third = DiveTank(id: 'c', name: 'back gas 2', order: 2);
    final n = namer([first, unnamed, third]);
    expect(n.title(unnamed), 'Air Back Gas 2');
    // The gas is in the title already.
    expect(n.titleWithGas(unnamed), 'Air Back Gas 2');
  });

  test('and is counted on when every form of it is taken', () {
    const unnamed = DiveTank(id: 'b', order: 1);
    final n = namer([
      const DiveTank(id: 'a', name: 'Cylinder 2'),
      unnamed,
      const DiveTank(id: 'c', name: 'Back Gas 2', order: 2),
      const DiveTank(id: 'd', name: 'Air Back Gas 2', order: 3),
    ]);
    expect(n.title(unnamed), 'Cylinder 2 2');
  });

  test('two cylinders sharing a sort order keep their places (#5500)', () {
    // Sidemount: both stored at order 0, right listed first.
    const right = DiveTank(id: 'r', role: TankRole.sidemountRight);
    const left = DiveTank(id: 'l', role: TankRole.sidemountLeft);
    const deco = DiveTank(id: 'd', order: 1);
    final n = namer([right, left, deco]);
    expect(n.title(deco), 'Cylinder 3');
    expect(n.orphanTitle(0), 'Cylinder 4');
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

  test('a stored name is the diver\'s own, whatever else carries it', () {
    // v430 cleared the names a download copied from a transmitter's label,
    // so a name left is one the diver chose, even one a transmitter shares.
    const tank = DiveTank(id: 'a', name: 'Swift GPS', presetName: 'al80');
    expect(namer([tank]).title(tank), 'Swift GPS');
  });

  group('an unnamed cylinder with a role goes by it', () {
    test('before its size', () {
      const left = DiveTank(
        id: 'l',
        volume: 11.1,
        role: TankRole.sidemountLeft,
      );
      const right = DiveTank(
        id: 'r',
        volume: 11.1,
        role: TankRole.sidemountRight,
        order: 1,
      );
      final n = namer([left, right]);
      expect(n.title(left), 'Sidemount Left');
      expect(n.title(right), 'Sidemount Right');
      expect(n.titledByRole(left), isTrue);
    });

    test('but not back gas, which most dives breathe', () {
      const tank = DiveTank(id: 'a', presetName: 'al80');
      final n = namer([tank]);
      expect(n.title(tank), 'AL80');
      expect(n.titledByRole(tank), isFalse);
    });

    test('nor a role guessed from a transmitter name', () {
      const tank = DiveTank(
        id: 'a',
        presetName: 'al80',
        role: TankRole.oxygenSupply,
        roleSource: TankRoleSource.transmitterName,
      );
      final n = namer([tank]);
      expect(n.title(tank), 'AL80');
      expect(n.titledByRole(tank), isFalse);
    });

    test('and its own name still comes first', () {
      const tank = DiveTank(id: 'a', name: 'Lefty', role: TankRole.deco);
      final n = namer([tank]);
      expect(n.title(tank), 'Lefty');
      expect(n.titledByRole(tank), isFalse);
    });

    test('with the gas in front where no gas chip shows', () {
      const deco = DiveTank(
        id: 'd',
        role: TankRole.deco,
        gasMix: GasMix(o2: 50),
      );
      const twin = DiveTank(id: 't', role: TankRole.twinSet, order: 1);
      final n = namer([deco, twin]);
      expect(n.titleWithGas(deco), 'EAN50 Deco');
      expect(n.titleWithGas(twin), 'Air Twin Set');
    });

    test('an oxygen supply of oxygen does not say it twice', () {
      const o2 = DiveTank(
        id: 'o',
        role: TankRole.oxygenSupply,
        gasMix: GasMix(o2: 100),
      );
      expect(namer([o2]).titleWithGas(o2), 'O₂ Supply');
    });

    test('nor when two oxygen supplies are told apart by gas', () {
      const oxygen = DiveTank(
        id: 'a',
        role: TankRole.oxygenSupply,
        gasMix: GasMix(o2: 100),
      );
      const ean80 = DiveTank(
        id: 'b',
        role: TankRole.oxygenSupply,
        gasMix: GasMix(o2: 80),
        order: 1,
      );
      final n = namer([oxygen, ean80]);
      expect(n.title(oxygen), 'O₂ Supply');
      expect(n.titleWithGas(oxygen), 'O₂ Supply');
      expect(n.title(ean80), 'EAN80 O₂ Supply');
    });

    test('nor when two of oxygen are numbered', () {
      const first = DiveTank(
        id: 'a',
        role: TankRole.oxygenSupply,
        gasMix: GasMix(o2: 100),
      );
      const second = DiveTank(
        id: 'b',
        role: TankRole.oxygenSupply,
        gasMix: GasMix(o2: 100),
        order: 1,
      );
      final n = namer([first, second]);
      expect(n.titleWithGas(second), 'O₂ Supply 2');
    });

    test('two with one role are told apart by their gas', () {
      const ean50 = DiveTank(
        id: 'a',
        role: TankRole.deco,
        gasMix: GasMix(o2: 50),
      );
      const oxygen = DiveTank(
        id: 'b',
        role: TankRole.deco,
        gasMix: GasMix(o2: 100),
        order: 1,
      );
      final n = namer([ean50, oxygen]);
      expect(n.title(ean50), 'EAN50 Deco');
      expect(n.title(oxygen), 'O2 Deco');
      // The gas is in the title already.
      expect(n.titleWithGas(oxygen), 'O2 Deco');
    });

    test('a role title names air in the app language (issue #5744)', () {
      const air = DiveTank(id: 'a', role: TankRole.stage);
      const ean50 = DiveTank(
        id: 'b',
        role: TankRole.stage,
        gasMix: GasMix(o2: 50),
        order: 1,
      );
      final de = CylinderNamer(
        l10n: lookupAppLocalizations(const Locale('de')),
        units: units,
        tanks: [air, ean50],
      );
      expect(de.title(air), contains('Luft'));
      expect(de.title(air), isNot(contains('Air')));
      expect(de.title(ean50), contains('EAN50'));
    });

    test('and by number when the gas is the same too', () {
      const first = DiveTank(
        id: 'a',
        role: TankRole.stage,
        gasMix: GasMix(o2: 50),
      );
      const second = DiveTank(
        id: 'b',
        role: TankRole.stage,
        gasMix: GasMix(o2: 50),
        order: 2,
      );
      const oxygen = DiveTank(
        id: 'c',
        role: TankRole.stage,
        gasMix: GasMix(o2: 100),
        order: 1,
      );
      // Numbered in the dive's list order, as the card shows them.
      final n = namer([first, oxygen, second]);
      expect(n.title(first), 'Stage 1');
      expect(n.title(second), 'Stage 2');
      expect(n.title(oxygen), 'O2 Stage');
      expect(n.titleWithGas(second), 'EAN50 Stage 2');
    });

    test('a role title another cylinder goes by as its name takes the gas', () {
      const named = DiveTank(id: 'a', name: 'Deco', gasMix: GasMix(o2: 32));
      const deco = DiveTank(
        id: 'b',
        role: TankRole.deco,
        gasMix: GasMix(o2: 50),
        order: 1,
      );
      final n = namer([named, deco]);
      expect(n.title(named), 'Deco');
      expect(n.title(deco), 'EAN50 Deco');
      expect(n.titleWithGas(deco), 'EAN50 Deco');
    });

    test('and its number when the gas is taken too', () {
      const plain = DiveTank(id: 'a', name: 'deco');
      const withGas = DiveTank(id: 'b', name: 'EAN50 Deco', order: 1);
      const deco = DiveTank(
        id: 'c',
        role: TankRole.deco,
        gasMix: GasMix(o2: 50),
        order: 2,
      );
      final n = namer([plain, withGas, deco]);
      expect(n.title(deco), 'Deco 3');
      expect(n.titleWithGas(deco), 'EAN50 Deco 3');
    });

    test('a number taken by another title is passed over', () {
      const named = DiveTank(id: 'a', name: 'EAN28 Stage');
      const leaner = DiveTank(
        id: 'b',
        role: TankRole.stage,
        gasMix: GasMix(o2: 28),
        order: 1,
      );
      const first = DiveTank(
        id: 'c',
        role: TankRole.stage,
        gasMix: GasMix(o2: 50),
        order: 2,
      );
      const second = DiveTank(
        id: 'd',
        role: TankRole.stage,
        gasMix: GasMix(o2: 50),
        order: 3,
      );
      final n = namer([named, leaner, first, second]);
      expect(n.title(first), 'Stage 1');
      expect(n.title(second), 'Stage 2');
      // "EAN28 Stage" is taken by a name and "Stage 2" by the second EAN50.
      expect(n.title(leaner), 'Stage 3');
    });

    test('an oxygen supply of oxygen whose title is taken is numbered, '
        'not given its gas twice', () {
      const named = DiveTank(id: 'a', name: 'O₂ Supply');
      const oxygen = DiveTank(
        id: 'b',
        role: TankRole.oxygenSupply,
        gasMix: GasMix(o2: 100),
        order: 1,
      );
      final n = namer([named, oxygen]);
      // The first cylinder in gas order, so its number is 1.
      expect(n.title(oxygen), 'O₂ Supply 1');
      expect(n.titleWithGas(oxygen), 'O₂ Supply 1');
    });

    test('in the order the diver\'s language puts role and gas', () {
      const deco = DiveTank(
        id: 'd',
        role: TankRole.deco,
        gasMix: GasMix(o2: 50),
      );
      const first = DiveTank(id: 'a', role: TankRole.stage, order: 1);
      const second = DiveTank(id: 'b', role: TankRole.stage, order: 2);
      final french = CylinderNamer(
        l10n: lookupAppLocalizations(const Locale('fr')),
        units: units,
        tanks: const [deco, first, second],
      );
      expect(french.titleWithGas(deco), 'Déco EAN50');
      expect(french.title(second), 'Stage 2');
      expect(french.titleWithGas(second), 'Stage 2 Air');
    });

    test('a named cylinder does not count toward the duplicates', () {
      const named = DiveTank(id: 'a', name: 'Lefty', role: TankRole.stage);
      const unnamed = DiveTank(id: 'b', role: TankRole.stage, order: 1);
      expect(namer([named, unnamed]).title(unnamed), 'Stage');
    });
  });

  test('titleWithGas adds the gas after a size', () {
    const tank = DiveTank(id: 'a', presetName: 'al80', gasMix: GasMix(o2: 32));
    expect(namer([tank]).titleWithGas(tank), 'AL80 (EAN32)');
  });

  test('a pressure series of no cylinder the dive holds is numbered on '
      'from the dive\'s own', () {
    const first = DiveTank(id: 'a', presetName: 'al80');
    const second = DiveTank(id: 'b', order: 1);
    final n = namer([first, second]);
    expect(n.orphanTitle(0), 'Cylinder 3');
    expect(n.seriesTitles(['a', 'gone', 'b', 'lost']), [
      'AL80 (Air)',
      'Cylinder 3',
      'Cylinder 2 (Air)',
      'Cylinder 4',
    ]);
  });

  test('titleById names a cylinder the dive holds, and no other', () {
    final n = namer(const [DiveTank(id: 'a', presetName: 'al80')]);
    expect(n.titleById('a'), 'AL80');
    expect(n.titleById('x'), isNull);
  });
}
