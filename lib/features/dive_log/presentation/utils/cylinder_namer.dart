import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a dive's cylinders are called, the same on every screen: the
/// Cylinders card, the profile's legend, tooltip and pinned strip, and the
/// gas consumption by segment card.
///
/// A cylinder goes by, in order:
///
/// 1. the name the diver gave it;
/// 2. its role, "Sidemount Left", "Deco" or "Hydrotank", except back gas,
///    which most dives breathe and so tells nothing apart. Two cylinders in
///    one role are told apart by their gas, "EAN50 Deco" and "O2 Deco", and
///    by number when that is the same too, "Stage 1" and "Stage 2";
/// 3. its size, the preset's name ("AL80") or its volume ("11.1 L");
/// 4. its number in the dive's cylinder order, "Cylinder 2".
///
/// A name that is only the label of a registered transmitter is not the
/// cylinder's name: a download filed the transmitter's name on the cylinder
/// it fed, so a dive could call one cylinder "Swift GPS" on the Cylinders
/// card and something else elsewhere. For the same reason a role the dive
/// computer guessed from a transmitter's name is not used either.
class CylinderNamer {
  CylinderNamer({
    required this.l10n,
    required this.units,
    required List<DiveTank> tanks,
    Iterable<String> transmitterLabels = const [],
  }) : _tanks = tanks,
       _numbers = _numbersOf(tanks),
       _byId = {for (final tank in tanks) tank.id: tank},
       _transmitterLabels = {
         for (final label in transmitterLabels)
           if (label.trim().isNotEmpty) _key(label),
       };

  /// The namer for [tanks] in a widget, which reads the diver's units and,
  /// when a cylinder has a name to check, the transmitter registry. Read
  /// through `.value`, so a reload keeps the previous registry rather than
  /// flashing transmitter names.
  factory CylinderNamer.watch(
    BuildContext context,
    WidgetRef ref,
    List<DiveTank> tanks,
  ) => CylinderNamer(
    l10n: context.l10n,
    units: ref.watch(unitFormatterProvider),
    tanks: tanks,
    transmitterLabels: _anyNamed(tanks)
        ? _labels(ref.watch(transmittersProvider).value)
        : const [],
  );

  /// [CylinderNamer.watch] outside a build, such as in a dialog opened from
  /// a tap.
  factory CylinderNamer.read(
    BuildContext context,
    WidgetRef ref,
    List<DiveTank> tanks,
  ) => CylinderNamer(
    l10n: context.l10n,
    units: ref.read(unitFormatterProvider),
    tanks: tanks,
    transmitterLabels: _anyNamed(tanks)
        ? _labels(ref.read(transmittersProvider).value)
        : const [],
  );

  static bool _anyNamed(List<DiveTank> tanks) =>
      tanks.any((t) => t.name?.trim().isNotEmpty ?? false);

  static List<String> _labels(List<Transmitter>? transmitters) => [
    for (final t in transmitters ?? const <Transmitter>[]) t.label,
  ];

  final AppLocalizations l10n;
  final UnitFormatter units;
  final List<DiveTank> _tanks;
  final Map<String, int> _numbers;
  final Map<String, DiveTank> _byId;
  final Set<String> _transmitterLabels;

  /// The diver's own name for [tank], or null when it has none.
  String? name(DiveTank tank) {
    final name = tank.name?.trim();
    if (name == null || name.isEmpty) return null;
    if (_transmitterLabels.contains(_key(name))) return null;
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
      size(tank) ??
      l10n.diveLog_tank_title(_numbers[tank.id] ?? 1);

  /// Whether [tank] goes by its role, so a label of the role beside the
  /// title would say it twice.
  bool titledByRole(DiveTank tank) => _roleTitles.containsKey(tank.id);

  /// [title] with the gas it held, for the places that show the cylinder
  /// without its gas chip beside it: "EAN50 Deco" for one called by its
  /// role, "AL80 (EAN32)" for any other.
  String titleWithGas(DiveTank tank) {
    final gas = tank.gasMix.name;
    final byRole = _roleTitles[tank.id];
    if (byRole == null) return '${title(tank)} ($gas)';
    return byRole.hasGas || _roleSaysGas(tank)
        ? byRole.title
        : l10n.diveLog_tank_roleWithGas(gas, byRole.title);
  }

  /// [title] for [tankId], or null when it names none of the dive's
  /// cylinders.
  String? titleById(String tankId) {
    final tank = _byId[tankId];
    return tank == null ? null : title(tank);
  }

  static String _key(String label) => label.trim().toLowerCase();

  /// Whether [tank]'s role names its gas already: an oxygen supply of
  /// oxygen, which "O2 O₂ Supply" would say twice.
  static bool _roleSaysGas(DiveTank tank) =>
      tank.role == TankRole.oxygenSupply && tank.gasMix.isOxygen;

  /// The title of each cylinder that goes by its role: one with no name of
  /// its own and a role that tells it apart. See the class comment.
  late final Map<String, _RoleTitle> _roleTitles = () {
    final byRole = <TankRole, List<DiveTank>>{};
    for (final tank in [
      ..._tanks,
    ]..sort((a, b) => a.order.compareTo(b.order))) {
      if (tank.role == TankRole.backGas ||
          tank.roleSource == TankRoleSource.transmitterName ||
          name(tank) != null) {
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
      for (final MapEntry(key: gas, value: same) in byGas.entries) {
        if (same.length == 1) {
          final tank = same.single;
          titles[tank.id] = _RoleTitle(
            _roleSaysGas(tank)
                ? label
                : l10n.diveLog_tank_roleWithGas(gas, label),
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
    return titles;
  }();

  /// Each cylinder's number, from 1, in the order the Cylinders card lists
  /// them.
  static Map<String, int> _numbersOf(List<DiveTank> tanks) {
    final ordered = [...tanks]..sort((a, b) => a.order.compareTo(b.order));
    return {for (final (index, tank) in ordered.indexed) tank.id: index + 1};
  }
}

/// A cylinder's title from its role, and whether it names the gas already.
class _RoleTitle {
  const _RoleTitle(this.title, {required this.hasGas});

  final String title;
  final bool hasGas;
}
