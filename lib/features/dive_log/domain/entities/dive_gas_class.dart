import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_cylinder_role.dart';

/// What a dive is called by its gas: Air, Nitrox or Trimix (issue #5510).
///
/// Divers name a dive after its bottom gas, so an air dive carrying an EAN50
/// deco bottle is an air dive and a 21/35 dive with EAN50 and oxygen is a
/// trimix dive. Insights, the query language's `gas` field and its `air`,
/// `nitrox` and `trimix` words, the Refine gas chips and the Excel export all
/// read this one rule. Its SQL twin is `diveGasClassSql`, and a test pins the
/// two to the same answers. The [name]s are the values both store.
enum DiveGasClass {
  air,
  nitrox,
  trimix;

  /// The class of a dive with [tanks], or null when none of them can name it
  /// (no cylinders, a suit inflation bottle only, an oxygen supply only).
  ///
  /// Reads the bottom-gas cylinders ([TankRole.isBottomGas]). On a CCR dive
  /// each cylinder's role is the one [ccrCylinderRole] gives, and only the
  /// diluent is bottom gas. A dive with no bottom-gas cylinder falls back to
  /// its other breathing cylinders, leaving out an oxygen supply, which never
  /// names a dive. Any helium makes it trimix; else any cylinder above 22%
  /// oxygen makes it nitrox, as `GasMix` names a cylinder; else air.
  static DiveGasClass? of(
    Iterable<DiveTank> tanks, {
    required DiveMode diveMode,
  }) {
    final ccr = diveMode == DiveMode.ccr;
    final breathed = [
      for (final t in tanks)
        if (t.role.isBreathingGas)
          (ccr ? ccrCylinderRole(t) : t.role, t.gasMix),
    ];
    bool bottom(TankRole role) =>
        ccr ? role == TankRole.diluent : role.isBottomGas;
    final fromBottom = [
      for (final (role, mix) in breathed)
        if (bottom(role)) mix,
    ];
    final mixes = fromBottom.isNotEmpty
        ? fromBottom
        : [
            for (final (role, mix) in breathed)
              if (role != TankRole.oxygenSupply) mix,
          ];
    if (mixes.isEmpty) return null;
    if (mixes.any((m) => m.he > 0)) return DiveGasClass.trimix;
    if (mixes.any((m) => m.o2 > 22)) return DiveGasClass.nitrox;
    return DiveGasClass.air;
  }
}
