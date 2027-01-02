import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart'
    show sameGasTolerancePct;
import 'package:submersion/features/dive_log/domain/services/open_circuit_gas_role.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_tank_slots.dart';

/// Dive Log's per-cylinder System selector (#5279).
///
/// The first cylinder's code is `Logbook.SupplyType` and every other
/// cylinder's is its `Tank.SupplyType`. A System describes one cylinder, so a
/// dive's mode comes from all of them together: a rebreather dive often lists
/// its bailout first and the rebreather's cylinder after it.
///
/// Codes 1 to 6 were checked against the app's selector on a Dive Log 4.2.0
/// export; 0 (open circuit), 1 and 2 also match Subsurface's Diving Log
/// importer, so the Windows program shares the mapping. DiveMate gives
/// `Tank.SupplyType` its own meaning and is read by `DiveMateValues` instead.
abstract final class DivingLogCylinderSystems {
  static const _openCircuit = 0;
  static const _scr = 1;
  static const _ccr = 2;
  static const _pscr = 3;
  static const _sidemount = 4;
  static const _surface = 5;
  static const _bailout = 6;

  /// The O2 share at or above which a CCR cylinder is the oxygen supply.
  /// Dive Log marks both of a rebreather's cylinders CCR without saying
  /// which is which; the oxygen cylinder is pure or nearly so, and a
  /// diluent is air, nitrox or trimix well below this.
  static const _oxygenSupplyMinO2Percent = 80.0;

  /// Sets [dive]'s mode and its cylinders' roles from their System codes,
  /// and returns note lines for the codes no field can hold. A cylinder
  /// whose code names no role takes the one its gas suggests, see
  /// [_applyGasRoles].
  ///
  /// The mode is set only when nothing else has: a computer that logged the
  /// dive in gauge mode keeps that. Bailout does not make a dive a
  /// rebreather dive on its own, since open circuit divers carry one too.
  static List<String> apply(Map<String, dynamic> dive, DivingLogRawDive raw) {
    final logbookCode = int.tryParse(raw.supplyType?.trim() ?? '');
    // Cylinder 0 is the Logbook row's, whose own SupplyType is the dive's.
    // A variant that also lists it in Tank may leave that row's code blank.
    final codes = [
      for (final t in raw.tanks)
        t.systemCode ?? (t.tankId == 0 ? logbookCode : null),
    ];
    // Whether cylinder 0 carries the Logbook code, so its role and note are
    // already that cylinder's. A Tank row 0 with a code of its own does not.
    final logbookOnTank = [
      for (var i = 0; i < raw.tanks.length; i++)
        if (raw.tanks[i].tankId == 0) codes[i],
    ].contains(logbookCode);
    // The Logbook code counts even when a Tank row 0 has a code of its own:
    // it is the dive's System, and the one Subsurface reads the mode from.
    final allCodes = [...codes, logbookCode];

    final mode = allCodes.contains(_ccr)
        ? DiveMode.ccr
        : allCodes.any((c) => c == _scr || c == _pscr)
        ? DiveMode.scr
        : null;
    if (mode != null && dive['diveMode'] == null) {
      dive['diveMode'] = mode.name;
    }

    final notes = <String>[];
    final tanks = dive['tanks'] as List<Map<String, dynamic>>? ?? const [];
    var sidemount = 0;
    for (var i = 0; i < codes.length && i < tanks.length; i++) {
      final role = _role(codes[i], raw.tanks[i].o2Percent, sidemount);
      if (role == TankRole.sidemountLeft || role == TankRole.sidemountRight) {
        sidemount++;
      }
      if (role != null) tanks[i]['role'] = role.name;
      final unmapped = _unmapped(codes[i]);
      if (unmapped != null) notes.add('Cylinder ${i + 1} system$unmapped');
    }
    _applyGasRoles(tanks, codes, raw, mode);
    if (!logbookOnTank) {
      // No cylinder carries this code, so a role it names has nowhere to go.
      final unmapped = switch (logbookCode) {
        _bailout => ': Bailout',
        _sidemount => ': Sidemount',
        _surface => ': Surface',
        _ => _unmapped(logbookCode),
      };
      if (unmapped != null) notes.add('System$unmapped');
    }
    return notes;
  }

  /// Gives the open circuit cylinders, whose System names no role, the role
  /// their gas suggests, as a dive computer download does (issue #6230).
  ///
  /// On an open circuit dive that is Deco for a rich gas, but only beside a
  /// cylinder the dive can have been breathed from, and never for the gas the
  /// dive starts on, in however many cylinders: a dive done on EAN50 keeps it
  /// as back gas, whatever else was carried. On a CCR dive with a known
  /// diluent every open circuit cylinder is carried to bail out to (issue
  /// #5801). Oxygen may as well be the rebreather's own, so it is left open
  /// without a System, and as Open Circuit too while no other cylinder can be
  /// the oxygen supply. A semi-closed dive, or a CCR dive without a diluent,
  /// says too little to tell, so its cylinders keep the importer's default.
  static void _applyGasRoles(
    List<Map<String, dynamic>> tanks,
    List<int?> codes,
    DivingLogRawDive raw,
    DiveMode? mode,
  ) {
    final roles = [for (final tank in tanks) tank['role']];
    final open = [
      for (var i = 0; i < codes.length && i < tanks.length; i++)
        if (roles[i] == null && (codes[i] ?? _openCircuit) == _openCircuit) i,
    ];
    if (mode == DiveMode.ccr && roles.contains(TankRole.diluent.name)) {
      bool holdsOxygen(int i) => _isOxygen(raw.tanks[i].o2Percent);
      final hasLoopOxygen =
          roles.contains(TankRole.oxygenSupply.name) ||
          open.any((i) => codes[i] == null && holdsOxygen(i));
      for (final i in open) {
        if (holdsOxygen(i) && (codes[i] == null || !hasLoopOxygen)) continue;
        tanks[i]['role'] = TankRole.bailout.name;
      }
      return;
    }
    if (mode != null) return;
    final byGas = {
      for (final i in open)
        i: openCircuitGasRole(raw.tanks[i].o2Percent ?? 21.0),
    };
    final hasBottomGas =
        byGas.containsValue(TankRole.backGas.name) ||
        roles.any(_bottomGasRoles.contains);
    if (!hasBottomGas) return;
    final first = raw.tanks[_firstBreathed(raw.samples, tanks)];
    for (final MapEntry(key: i, value: role) in byGas.entries) {
      if (role == TankRole.deco.name && !_sameGas(raw.tanks[i], first)) {
        tanks[i]['role'] = role;
      }
    }
  }

  static bool _sameGas(DivingLogRawTank a, DivingLogRawTank b) =>
      ((a.o2Percent ?? 21.0) - (b.o2Percent ?? 21.0)).abs() <=
          sameGasTolerancePct &&
      ((a.hePercent ?? 0.0) - (b.hePercent ?? 0.0)).abs() <=
          sameGasTolerancePct;

  /// The position of the cylinder the dive starts on: the one its profile
  /// names first, else the Logbook row's.
  static int _firstBreathed(
    List<DivingLogRawSample> samples,
    List<Map<String, dynamic>> tanks,
  ) {
    for (final sample in samples) {
      final tankId = sample.tankId;
      if (tankId != null) {
        return DivingLogTankSlots.position(tankId, tanks) ?? 0;
      }
    }
    return 0;
  }

  static bool _isOxygen(double? o2Percent) =>
      (o2Percent ?? 21.0) >= _oxygenSupplyMinO2Percent;

  /// The roles a System names for a cylinder that can carry the whole dive.
  static final _bottomGasRoles = {
    TankRole.sidemountLeft.name,
    TankRole.sidemountRight.name,
    TankRole.surfaceSupply.name,
  };

  /// The role a code names, or null to keep the importer's default.
  ///
  /// Dive Log records that a cylinder is sidemount but not on which side,
  /// so the first is taken as left and the rest as right, as DiveMate's are.
  static TankRole? _role(int? code, double? o2Percent, int sidemountIndex) =>
      switch (code) {
        _bailout => TankRole.bailout,
        // A hose from the surface (issue #5753). The size Dive Log may
        // keep for it is cleared when the dive is stored.
        _surface => TankRole.surfaceSupply,
        _sidemount =>
          sidemountIndex == 0
              ? TankRole.sidemountLeft
              : TankRole.sidemountRight,
        _ccr => _isOxygen(o2Percent) ? TankRole.oxygenSupply : TankRole.diluent,
        _ => null,
      };

  /// The note text after "system" for a code nothing else keeps, or null.
  /// PSCR imports as SCR, which does not say passive; an unknown code is
  /// kept as recorded rather than guessed. Surface supply is a role (issue
  /// #5753), so it needs no note.
  static String? _unmapped(int? code) => switch (code) {
    null || 0 || _scr || _ccr || _sidemount || _bailout || _surface => null,
    _pscr => ': PSCR',
    _ => ' (Dive Log): $code',
  };
}
