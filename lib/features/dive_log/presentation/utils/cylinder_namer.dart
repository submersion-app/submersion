import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a dive's cylinders are called, the same on every screen: the
/// Cylinders card, the profile's legend, tooltip and pinned strip, the gas
/// consumption by segment card, the gas switch editor and the tank reassign
/// sheet and picker.
///
/// A cylinder goes by, in order:
///
/// 1. the name the diver gave it;
/// 2. its role, "Sidemount Left", "Deco" or "Hydrotank", except back gas,
///    which most dives breathe and so tells nothing apart. Two cylinders in
///    one role are told apart by their gas, "EAN50 Deco" and "O2 Deco", and
///    by number when that is the same too, "Stage 1" and "Stage 2". A role
///    title another cylinder already goes by as its own name takes the gas,
///    then the cylinder's number, so no two cylinders read the same;
/// 3. its size, the preset's name ("AL80") or its volume ("11.1 L"), when
///    no other cylinder on the dive goes by it: two unnamed AL80s on a
///    sidemount dive would read the same on every screen;
/// 4. its number, its place in the dive's cylinders in gas order whatever
///    order they are given in (issue #5806), "Cylinder 2",
///    with its role, "Back Gas 2", when another cylinder goes by "Cylinder
///    2", and with its gas too when that is taken as well.
///
/// A role the dive computer guessed from a transmitter's name is not used:
/// it is a guess, where the diver's own role is configuration. A cylinder
/// name a download copied from a transmitter's label was cleared at v430
/// (`clearTransmitterLabelTankNames`), so a stored name is the diver's own.
class CylinderNamer {
  /// [asListed] numbers [tanks] as given instead: for the cylinder editor,
  /// whose rows hold still while a mix is typed (issue #5806).
  CylinderNamer({
    required this.l10n,
    required this.units,
    required List<DiveTank> tanks,
    bool asListed = false,
  }) : _tanks = asListed ? tanks : tanks.inGasOrder,
       _byId = {for (final tank in tanks) tank.id: tank};

  /// The namer for [tanks] in a widget, in the diver's units.
  factory CylinderNamer.watch(
    BuildContext context,
    WidgetRef ref,
    List<DiveTank> tanks, {
    bool asListed = false,
  }) => CylinderNamer(
    l10n: context.l10n,
    units: ref.watch(unitFormatterProvider),
    tanks: tanks,
    asListed: asListed,
  );

  /// [CylinderNamer.watch] outside a build, such as in a dialog opened from
  /// a tap.
  factory CylinderNamer.read(
    BuildContext context,
    WidgetRef ref,
    List<DiveTank> tanks, {
    bool asListed = false,
  }) => CylinderNamer(
    l10n: context.l10n,
    units: ref.read(unitFormatterProvider),
    tanks: tanks,
    asListed: asListed,
  );

  final AppLocalizations l10n;
  final UnitFormatter units;
  final List<DiveTank> _tanks;
  final Map<String, DiveTank> _byId;

  /// The diver's own name for [tank], or null when it has none.
  String? name(DiveTank tank) {
    final name = tank.name?.trim();
    if (name == null || name.isEmpty) return null;
    return name;
  }

  /// [tank]'s size: its preset's name, else its volume; null without either.
  String? size(DiveTank tank) {
    final preset = tank.presetName == null
        ? null
        : TankPresets.byName(tank.presetName!);
    if (preset != null) return preset.displayName;
    final volume = tank.volume;
    if (volume == null || volume <= 0) return null;
    return units.formatTankVolume(
      volume,
      tank.workingPressure,
      cuftDecimals: 1,
    );
  }

  /// What [tank] is called: see the class comment.
  String title(DiveTank tank) =>
      name(tank) ??
      _roleTitles[tank.id]?.title ??
      _sizeTitle(tank) ??
      _numberTitle(tank).title;

  /// [tank]'s number title, "Cylinder 2", or, when another cylinder goes by
  /// that, the first of these no title on the dive uses: the number with the
  /// cylinder's role, "Back Gas 2", then with its gas too, "Air Back Gas 2",
  /// then the number title counted on, "Cylinder 2 2". The number stays the
  /// cylinder's place throughout; numbers differ between cylinders, so two
  /// number titles never meet.
  _NumberTitle _numberTitle(DiveTank tank) {
    final number = _numbers[tank.id] ?? 1;
    final plain = l10n.diveLog_tank_title(number);
    final byRole = l10n.diveLog_tank_roleNumbered(
      tank.role.localizedName(l10n),
      number,
    );
    for (final candidate in [
      // A hose is no cylinder (issue #5753): never "Cylinder 2".
      if (tank.role.isCylinder) (title: plain, hasGas: false, namesRole: false),
      (title: byRole, hasGas: false, namesRole: true),
      (
        title: l10n.diveLog_tank_roleWithGas(
          tank.gasMix.localizedName(l10n),
          byRole,
        ),
        hasGas: true,
        namesRole: true,
      ),
    ]) {
      if (!_otherTitles.contains(_key(candidate.title))) return candidate;
    }
    for (var count = 2; ; count++) {
      final candidate = l10n.diveLog_tank_roleNumbered(plain, count);
      if (!_otherTitles.contains(_key(candidate))) {
        return (title: candidate, hasGas: false, namesRole: false);
      }
    }
  }

  /// The titles, keyed as [_key], that are not number titles: the diver's
  /// own names, role titles and size titles.
  late final Set<String> _otherTitles = {
    ..._ownNames,
    for (final roleTitle in _roleTitles.values) _key(roleTitle.title),
    for (final tank in _tanks)
      if (name(tank) == null && !_roleTitles.containsKey(tank.id))
        if (_sizeTitle(tank) case final size?) _key(size),
  };

  /// The names, keyed as [_key], the diver gave the dive's cylinders.
  late final Set<String> _ownNames = {
    for (final tank in _tanks)
      if (name(tank) case final own?) _key(own),
  };

  /// [size] as [tank]'s title, or null when another cylinder goes by it.
  String? _sizeTitle(DiveTank tank) {
    final size = this.size(tank);
    if (size == null || _sharedSizes.contains(_key(size))) return null;
    return size;
  }

  /// The sizes, keyed as [_key], that would title more than one cylinder,
  /// or that another cylinder goes by as its own name or role title.
  late final Set<String> _sharedSizes = () {
    final taken = {
      ..._ownNames,
      for (final roleTitle in _roleTitles.values) _key(roleTitle.title),
    };
    final seen = <String>{};
    final shared = <String>{};
    for (final tank in _tanks) {
      if (name(tank) != null || _roleTitles.containsKey(tank.id)) continue;
      final size = this.size(tank);
      if (size == null) continue;
      final key = _key(size);
      if (taken.contains(key) || !seen.add(key)) shared.add(key);
    }
    return shared;
  }();

  /// Whether [tank] goes by its role, so a label of the role beside the
  /// title would say it twice.
  bool titledByRole(DiveTank tank) => _roleTitles.containsKey(tank.id);

  /// Whether [tank]'s title says its role, by its role or by the number
  /// with its role ("Back Gas 2"), so a role line beneath would repeat it.
  bool titleNamesRole(DiveTank tank) =>
      titledByRole(tank) ||
      (name(tank) == null &&
          _sizeTitle(tank) == null &&
          _numberTitle(tank).namesRole);

  /// [title] with the gas it held, for the places that show the cylinder
  /// without its gas chip beside it: "EAN50 Deco" for one called by its
  /// role, "AL80 (EAN32)" for any other.
  String titleWithGas(DiveTank tank) {
    final gas = tank.gasMix.localizedName(l10n);
    final byRole = _roleTitles[tank.id];
    if (byRole == null) {
      // A number title that had to take its gas to stand apart says it.
      if (name(tank) == null && _sizeTitle(tank) == null) {
        final number = _numberTitle(tank);
        return number.hasGas ? number.title : '${number.title} ($gas)';
      }
      return '${title(tank)} ($gas)';
    }
    final saysGas = byRole.hasGas || _isOxygenSupplyOfOxygen(tank);
    return saysGas
        ? byRole.title
        : l10n.diveLog_tank_roleWithGas(gas, byRole.title);
  }

  /// [title] for [tankId], or null when it names none of the dive's
  /// cylinders.
  String? titleById(String tankId) {
    final tank = _byId[tankId];
    return tank == null ? null : title(tank);
  }

  /// What a pressure series names when the dive holds no cylinder of its
  /// id, the [ordinal]th such series (from 0): numbered on from the dive's
  /// own cylinders, so it never reads as one of them.
  String orphanTitle(int ordinal) =>
      l10n.diveLog_tank_title(_tanks.length + ordinal + 1);

  /// The title of each of [seriesIds] (a pressure series per cylinder id,
  /// in the order they are shown), with the gas: [titleWithGas] for a
  /// cylinder the dive holds, [orphanTitle] for one it does not.
  List<String> seriesTitles(List<String> seriesIds) {
    var orphans = 0;
    return [
      for (final id in seriesIds)
        switch (_byId[id]) {
          final tank? => titleWithGas(tank),
          null => orphanTitle(orphans++),
        },
    ];
  }

  /// An oxygen supply holding oxygen, whose role names the gas already.
  static bool _isOxygenSupplyOfOxygen(DiveTank tank) =>
      tank.role == TankRole.oxygenSupply && tank.gasMix.isOxygen;

  static String _key(String title) => title.trim().toLowerCase();

  /// The title of each cylinder that goes by its role: one with no name of
  /// its own and a role that tells it apart. See the class comment.
  late final Map<String, _RoleTitle> _roleTitles = () {
    final byRole = <TankRole, List<DiveTank>>{};
    final names = <String>{};
    // In gas order, as the Cylinders card shows them, so "Stage 1" is the
    // first stage there.
    for (final tank in _tanks) {
      final own = name(tank);
      if (own != null) {
        names.add(_key(own));
        continue;
      }
      if (tank.role == TankRole.backGas ||
          tank.roleSource == TankRoleSource.transmitterName) {
        continue;
      }
      byRole.putIfAbsent(tank.role, () => []).add(tank);
    }
    final titles = <String, _RoleTitle>{};
    for (final MapEntry(key: role, value: tanks) in byRole.entries) {
      final label = role.localizedName(l10n);
      if (tanks.length == 1) {
        titles[tanks.single.id] = _RoleTitle(label, hasGas: false);
        continue;
      }
      final byGas = <String, List<DiveTank>>{};
      for (final tank in tanks) {
        byGas.putIfAbsent(tank.gasMix.name, () => []).add(tank);
      }
      // Grouped by the English name; titled in the app language (#5744).
      for (final same in byGas.values) {
        if (same.length == 1) {
          final tank = same.single;
          titles[tank.id] = _isOxygenSupplyOfOxygen(tank)
              ? _RoleTitle(label, hasGas: true)
              : _RoleTitle(
                  l10n.diveLog_tank_roleWithGas(
                    tank.gasMix.localizedName(l10n),
                    label,
                  ),
                  hasGas: true,
                );
          continue;
        }
        for (final (index, tank) in same.indexed) {
          titles[tank.id] = _RoleTitle(
            l10n.diveLog_tank_roleNumbered(label, index + 1),
            hasGas: false,
          );
        }
      }
    }
    if (names.isEmpty) return titles;
    // Every title in use, so a replacement below repeats none of them.
    final taken = {
      ...names,
      for (final roleTitle in titles.values) _key(roleTitle.title),
    };
    return {
      for (final MapEntry(key: id, value: roleTitle) in titles.entries)
        id: names.contains(_key(roleTitle.title))
            ? _clearOf(taken, roleTitle, _byId[id]!)
            : roleTitle,
    };
  }();

  /// A title for [tank] in place of [roleTitle], which another cylinder
  /// goes by as its own name: with the gas, then numbered from the
  /// cylinder's own number up to one no title in [taken] uses. The title
  /// chosen joins [taken].
  _RoleTitle _clearOf(Set<String> taken, _RoleTitle roleTitle, DiveTank tank) {
    final label = tank.role.localizedName(l10n);
    // An oxygen supply of oxygen names its gas already.
    if (!roleTitle.hasGas && !_isOxygenSupplyOfOxygen(tank)) {
      final withGas = l10n.diveLog_tank_roleWithGas(
        tank.gasMix.localizedName(l10n),
        label,
      );
      if (taken.add(_key(withGas))) return _RoleTitle(withGas, hasGas: true);
    }
    var number = _numbers[tank.id] ?? 1;
    while (!taken.add(_key(l10n.diveLog_tank_roleNumbered(label, number)))) {
      number++;
    }
    return _RoleTitle(
      l10n.diveLog_tank_roleNumbered(label, number),
      hasGas: false,
    );
  }

  /// Each cylinder's number, from 1: its place in gas order, as the
  /// Cylinders card lists it, not its sort order, which two cylinders can
  /// share (issue #5500).
  late final Map<String, int> _numbers = {
    for (final (index, tank) in _tanks.indexed) tank.id: index + 1,
  };
}

/// A cylinder's number title, whether it names the gas already, and whether
/// it names the role.
typedef _NumberTitle = ({String title, bool hasGas, bool namesRole});

/// A cylinder's title from its role, and whether it names the gas already.
class _RoleTitle {
  const _RoleTitle(this.title, {required this.hasGas});

  final String title;
  final bool hasGas;
}
