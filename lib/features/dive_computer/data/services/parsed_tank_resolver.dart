import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/profile/surfacing_pressure.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';

part 'parsed_tank_resolver_ccr_diluent.dart';

/// Resolve a parsed dive's gas mixes to concrete cylinders, shared by the
/// live-download mapper and the reparse service so they stay consistent.
///
/// Every reported gas mix yields a cylinder. A cylinder backed by a transmitter
/// keeps its tank index (so per-sample pressure still links by `sample.tankIndex`)
/// and is labeled with the gas actually breathed on it: Shearwater never links a
/// tank to a gas mix (`tank.gasMixIndex` is `DC_GASMIX_UNKNOWN`), so the old
/// "first gas mix" fallback both mislabeled the transmitter and dropped any gas
/// used without one (e.g. a deco bottle). Gases with no tank become pressureless
/// cylinders.
///
/// When [trimAtSurfacing] is set, each cylinder's end pressure is read at the
/// moment the diver surfaced rather than at the end of the recording. Dive
/// computers keep logging topside, and a rebreather oxygen cylinder feeding a
/// constant mass flow orifice bleeds down through it once the valve is closed,
/// so the computer's own end pressure can be a small fraction of what was
/// actually left at the end of the dive (issue #1092).
///
/// [vendor] is the computer's manufacturer as libdivecomputer names it. It
/// tells a role the computer took from a transmitter's name apart from one
/// it reports as its own data (issue #2595); see [_roleSourceOf].
List<DownloadedTank> resolveParsedTanks(
  pigeon.ParsedDive parsed, {
  bool trimAtSurfacing = true,
  String? vendor,
}) => _resolveCylinders(
  parsed,
  trimAtSurfacing: trimAtSurfacing,
  vendor: vendor,
).tanks;

/// The gas mix of the first cylinder tagged [TankRole.diluent] among
/// [tanks], or null when none carries that role.
///
/// Shared by the download mapper and the reparse service so a dive's
/// dive-level diluent field (issue #1879) is always derived the same way a
/// diluent cylinder was already identified, rather than re-deriving it from
/// raw tank usage a second time.
({double o2, double he})? resolveDiluentGas(List<DownloadedTank> tanks) {
  for (final tank in tanks) {
    if (tank.role == TankRole.diluent.name) {
      return (o2: tank.o2Percent, he: tank.hePercent);
    }
  }
  return null;
}

/// Derive the dive's gas switches from per-sample gas-mix transitions, keyed by
/// the cylinder index assigned by [resolveParsedTanks].
///
/// Shearwater (and most air-integrated computers) report gas changes as
/// per-sample `DC_SAMPLE_GASMIX` rather than discrete `gaschange` events, so the
/// only authoritative record of when a gas was switched is a change in
/// `sample.gasMixIndex`. The first observed gas is the baseline (it is the
/// starting tank in the gas-usage timeline, not a switch); every later change to
/// a different gas mix becomes a [GasSwitchEvent] pointing at the cylinder that
/// holds that gas.
List<GasSwitchEvent> resolveGasSwitches(pigeon.ParsedDive parsed) {
  final gasIndexToTankIndex = _resolveCylinders(
    parsed,
    trimAtSurfacing: false,
  ).gasIndexToTankIndex;
  if (gasIndexToTankIndex.isEmpty) {
    return const [];
  }
  return [
    for (final change in breathedGasSequence(parsed).skip(1))
      if (gasIndexToTankIndex[change.gasIndex] case final tankIndex?)
        GasSwitchEvent(
          timeSeconds: change.timeSeconds,
          depth: change.depthMeters,
          toTankIndex: tankIndex,
        ),
  ];
}

/// One entry of [breathedGasSequence]: the sample at which the diver started
/// breathing the gas mix at position [gasIndex] in `ParsedDive.gasMixes`.
typedef BreathedGas = ({int timeSeconds, double depthMeters, int gasIndex});

/// The gases [parsed] was breathed on, in order: the starting gas first, then
/// one entry for every later change to a different gas mix.
///
/// Every entry after the first is a gas switch. Callers that number cylinders
/// their own way (the file importers, whose tank lists come from the source
/// file rather than from libdivecomputer) map each gas index themselves;
/// [resolveGasSwitches] maps it onto the cylinders of [resolveParsedTanks].
List<BreathedGas> breathedGasSequence(pigeon.ParsedDive parsed) {
  final gasCount = parsed.gasMixes.length;
  // Sort by time, tie-broken by original order, so the same raw bytes always
  // yield identical switches (List.sort is not guaranteed stable).
  final indexed =
      [for (var i = 0; i < parsed.samples.length; i++) (i, parsed.samples[i])]
        ..sort((a, b) {
          final byTime = a.$2.timeSeconds.compareTo(b.$2.timeSeconds);
          return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
        });

  final sequence = <BreathedGas>[];
  for (final (_, s) in indexed) {
    final gasIndex = s.gasMixIndex;
    // Treat a sample with no usable gas (null, or an index that names no gas
    // mix, e.g. an out-of-range/sentinel value) as carrying no gas info: skip
    // it without disturbing the baseline, so a stray value can't suppress or
    // fabricate a later switch.
    if (gasIndex == null || gasIndex < 0 || gasIndex >= gasCount) {
      continue;
    }
    if (sequence.isNotEmpty && sequence.last.gasIndex == gasIndex) {
      continue;
    }
    sequence.add((
      timeSeconds: s.timeSeconds,
      depthMeters: s.depthMeters,
      gasIndex: gasIndex,
    ));
  }
  return sequence;
}

/// The [TankRole] of a cylinder with no transmitter holding the gas mix at
/// [gasIndex] in `parsed.gasMixes`: the role [resolveParsedTanks] gives the
/// same gas, so the gas's own usage tag and, on a rebreather dive, the bailout
/// ranking apply. An inferred diluent (issue #1801) counts as a usage tag.
TankRole sensorlessTankRole(pigeon.ParsedDive parsed, int gasIndex) {
  final gasMixes = _gasMixesWithInferredDiluent(
    parsed,
    _inferredDiluentGasIndex(parsed),
  );
  return TankRole.values.byName(
    _inferSensorlessRoles(gasMixes, [gasIndex], parsed.diveMode)[gasIndex]!,
  );
}

/// The resolved cylinders plus the map from each gas-mix index to the cylinder
/// index that holds it, so tank labeling and gas-switch derivation share one
/// gas-to-cylinder assignment and cannot drift apart.
class _ResolvedCylinders {
  final List<DownloadedTank> tanks;
  final Map<int, int> gasIndexToTankIndex;

  const _ResolvedCylinders(this.tanks, this.gasIndexToTankIndex);
}

_ResolvedCylinders _resolveCylinders(
  pigeon.ParsedDive parsed, {
  required bool trimAtSurfacing,
  String? vendor,
}) {
  // A CCR dive whose computer tagged no diluent gets one inferred (issue
  // #1801). Gas roles read it like a tag the computer set; a transmitter and
  // the unused-bailout skip need more (see below and [_unusedOcGasTest]).
  final inferredDiluent = _inferredDiluentGasIndex(parsed);
  final gasMixes = _gasMixesWithInferredDiluent(parsed, inferredDiluent);
  final gasIndexToTankIndex = <int, int>{};
  final isUnusedOcGas = _unusedOcGasTest(
    parsed,
    gasMixes,
    diluentInferred: inferredDiluent != null,
  );

  // No tank records: one pressureless cylinder per gas mix. Gauge (bottom-timer)
  // dives are the exception -- they log depth+time only, so stay tankless rather
  // than gain a fabricated air/gas cylinder. Real tank records the computer
  // reports (handled below) are kept even for gauge, so switching a downloaded
  // gauge dive back to OC is lossless.
  if (parsed.tanks.isEmpty) {
    if (parsed.diveMode == 'gauge') {
      return const _ResolvedCylinders([], {});
    }
    final tanks = <DownloadedTank>[];
    final roles = _inferSensorlessRoles(gasMixes, [
      for (var i = 0; i < gasMixes.length; i++) i,
    ], parsed.diveMode);
    for (var i = 0; i < gasMixes.length; i++) {
      final g = gasMixes[i];
      gasIndexToTankIndex[i] = g.index;
      tanks.add(
        DownloadedTank(
          index: g.index,
          o2Percent: g.o2Percent,
          hePercent: g.hePercent,
          role: roles[i],
          unusedOcGas: isUnusedOcGas(i),
        ),
      );
    }
    return _ResolvedCylinders(tanks, gasIndexToTankIndex);
  }

  // Gas indices are positions into gasMixes (every bridge sets GasMix.index == i).
  // Scanned only once there are tank records to correct: a tankless dive
  // synthesizes pressureless cylinders that have no end pressure to trim.
  final points = _surfacingPoints(parsed.samples);
  // Grouped and glitch-scanned once, for the surfacing rule and the
  // endpoint check alike.
  final tankReadings = tankReadingsOf(points);
  // Read whatever [trimAtSurfacing] says: a live download is parsed before
  // the diver it is filed under is known, and each tank keeps both end
  // pressures for the import to choose from with that diver's switch
  // (issue #5000).
  final surfacingReadings = surfacingTankReadings(
    points,
    tankReadings: tankReadings,
  );
  final result = <DownloadedTank>[];
  final consumed = <int>{};
  final timeline = breathedGasSequence(parsed);
  final drainable = _drainableGasTest(parsed, gasMixes);
  // A fall after surfacing is no breathing: a regulator purged once its
  // valve is closed, or a bleed-down (#1092), would credit the last gas.
  final surfacedAt = lastTimeBelowSurfaceThreshold([
    for (final p in points) (t: p.timeSeconds, depth: p.depthMeters),
  ]);

  for (final tank in parsed.tanks) {
    final gasIndex = _resolveTankGasIndex(
      tank,
      parsed.samples,
      gasMixes,
      readings: tankReadings[tank.index],
      timeline: timeline,
      drainable: drainable,
      surfacedAt: surfacedAt,
    );
    final gas = gasIndex != null ? gasMixes[gasIndex] : null;
    if (gasIndex != null) {
      consumed.add(gasIndex);
      gasIndexToTankIndex[gasIndex] = tank.index;
    }
    // Resolve the role first: Shearwater HP CCR pressure records tag the O2
    // tank with DC_USAGE_OXYGEN but never link it to a gas mix (it carries
    // DC_GASMIX_UNKNOWN, see the class comment above), so `gas` is null here
    // even though the role is known. The O2-heuristic inputs below don't
    // matter for that case: DC_USAGE_OXYGEN short-circuits _inferRole before
    // they're consulted.
    // A tank record with no usage tag of its own that the computer linked to
    // a gas holds that gas, so it takes the role the gas gets with no tank
    // record: the gas mix's tag (an inferred diluent included) and on CCR the
    // bailout ranking (issue #1801; Divesoft and Atomics link every gas this
    // way). One placed only by its pressure falling keeps the threshold: an
    // unused bailout cools while the diver is on the loop, too.
    final untagged = tank.usage == null || tank.usage == 0;
    final role = untagged && gasIndex != null && gasIndex == tank.gasMixIndex
        ? _inferSensorlessRoles(gasMixes, [
            gasIndex,
          ], parsed.diveMode)[gasIndex]!
        : _inferRole(tank.usage, gas?.o2Percent ?? 21.0);
    // No gas mixes (e.g. gauge mode): default to air rather than mislabel,
    // except a CCR oxygen supply cylinder, which is pure O2 by definition
    // (#726) -- unlike air, that default isn't a guess.
    final o2 =
        gas?.o2Percent ?? (role == TankRole.oxygenSupply.name ? 100.0 : 21.0);
    final he = gas?.hePercent ?? 0.0;
    // Shearwater's begin/end pressures are the first and last non-zero
    // samples, so a dropout or a pre-valve lead-in at either end becomes
    // the cylinder's pressure (#2441).
    final ofTank = tankReadings[tank.index];
    final readings = ofTank?.readings ?? const <PressureReading>[];
    final scanned = ofTank?.scan ?? PressureGlitchScan.none;
    // An Avelo Hydrotank's early pump-in or a purge is no lead-in or misread
    // (issue #4657): only a reading no cylinder holds is a glitch on it.
    final glitches = TankRole.fromName(role).isUnmeasuredBreathingGas
        ? impossibleReadingGlitchesOnly(readings, scanned)
        : scanned;
    final endAsLogged = replaceGlitchedEndpoint(
      reportedBar: tank.endPressureBar,
      readings: readings,
      atStart: false,
      scan: glitches,
    );
    final endAtSurfacing = trimEndPressureBar(
      reportedBar: endAsLogged,
      reading: surfacingReadings[tank.index],
    );
    result.add(
      DownloadedTank(
        index: tank.index,
        o2Percent: o2,
        hePercent: he,
        startPressure: replaceGlitchedEndpoint(
          reportedBar: tank.startPressureBar,
          readings: readings,
          atStart: true,
          scan: glitches,
        ),
        endPressure: trimAtSurfacing ? endAtSurfacing : endAsLogged,
        surfacingEnd: endAsLogged != null && endAtSurfacing != endAsLogged
            ? SurfacingEndPressure(
                asLogged: endAsLogged,
                atSurfacing: endAtSurfacing!,
              )
            : null,
        volumeLiters: tank.volumeLiters,
        role: role,
        roleSource: _roleSourceOf(tank, parsed.diveMode, vendor),
        transmitterSerial: _transmitterSerial(tank.transmitterSerial),
        mixRecorded: gas != null,
      ),
    );
  }

  // Pressureless cylinder for any gas not on a transmitter; indices sit above
  // every real tank/sample index so they never capture per-sample pressure.
  // These are sensorless cylinders, so they get the same roles a tankless dive
  // gives its gases: the gas's own usage tag first, then on CCR the bailout
  // ranking (issue #2318). The breathed diluent goes first, so a dive whose
  // diluent has no transmitter still gets the one used, not merely the first
  // programmed one, from [resolveDiluentGas].
  final breathedDiluent = _breathedDiluentIndex(parsed.samples, gasMixes);
  final unclaimed = [
    if (breathedDiluent != null && !consumed.contains(breathedDiluent))
      breathedDiluent,
    for (var i = 0; i < gasMixes.length; i++)
      if (!consumed.contains(i) && i != breathedDiluent) i,
  ];
  final unclaimedRoles = _inferSensorlessRoles(
    gasMixes,
    unclaimed,
    parsed.diveMode,
  );
  var nextIndex = _firstFreeIndex(parsed);
  for (final i in unclaimed) {
    gasIndexToTankIndex[i] = nextIndex;
    result.add(
      DownloadedTank(
        index: nextIndex++,
        o2Percent: gasMixes[i].o2Percent,
        hePercent: gasMixes[i].hePercent,
        role: unclaimedRoles[i],
        unusedOcGas: isUnusedOcGas(i),
      ),
    );
  }

  return _ResolvedCylinders(result, gasIndexToTankIndex);
}

/// The native layer sends zero for "no transmitter"; keep that out of the
/// stored identity so two serial-less tanks never look like the same cylinder.
String? _transmitterSerial(int? serial) =>
    serial == null || serial <= 0 ? null : '$serial';

/// [TankRoleSource.transmitterName] when [tank]'s oxygen or diluent usage
/// is the first letter of the name the diver gave its transmitter, else null.
///
/// In its CCR and SCR modes libdivecomputer's Shearwater parser sets a
/// wireless transmitter's usage from nothing else ("O..." oxygen, "D..."
/// diluent), so a bailout named "OC" arrives as the oxygen supply (issue
/// #2595). Two Shearwater cases are the computer's own data and stay
/// unflagged: HP CCR pressure channels, whose roles the hardware fixes and
/// which have no transmitter serial, and every usage on another vendor
/// (Suunto takes it from the gas's own setting, Halcyon from its records).
/// A wireless transmitter from before Shearwater logged serials cannot be
/// told apart from an HP CCR channel, so it is left unflagged as well.
TankRoleSource? _roleSourceOf(
  pigeon.TankInfo tank,
  String? diveMode,
  String? vendor,
) {
  final isShearwater = vendor?.trim().toLowerCase() == 'shearwater';
  final onTheLoop = diveMode == 'ccr' || diveMode == 'scr';
  final tagged = tank.usage == 1 || tank.usage == 2;
  final wireless = _transmitterSerial(tank.transmitterSerial) != null;
  return isShearwater && onTheLoop && tagged && wireless
      ? TankRoleSource.transmitterName
      : null;
}

/// The O2 percentage at or above which a gas with no reported usage is a deco
/// gas. Shared by [_inferRole] and [_inferSensorlessRoles] so the two never
/// disagree on it.
const double _decoMinO2Percent = 41.0;

/// Infer a cylinder [TankRole] (returned as its `.name`). The computer's tank
/// [usage] (libdivecomputer `dc_usage_t`: 1=oxygen, 2=diluent, 4=the Avelo
/// Hydrotank, a fork extension) is authoritative when present; otherwise fall
/// back to an open-circuit gas heuristic where a mix of [_decoMinO2Percent]
/// O2 or more is a deco gas. Everything else is back gas.
///
/// Helium does not change the answer: an accelerated-deco gas is often a
/// trimix such as 50/20, blended to soften the helium swing at the switch,
/// and it is still a deco gas (#1905).
String _inferRole(int? usage, double o2Percent) {
  switch (usage) {
    case 1: // DC_USAGE_OXYGEN
      return TankRole.oxygenSupply.name;
    case 2: // DC_USAGE_DILUENT
      return TankRole.diluent.name;
    case 4: // DC_USAGE_HYDROTANK, a fork extension (issue #4657)
      return TankRole.hydrotank.name;
  }
  return openCircuitGasRole(o2Percent);
}

/// The open-circuit role (as its `.name`) for a gas with no usage tag: deco at
/// [_decoMinO2Percent] O2 or more, back gas below it. Before #2319 this was
/// also the role of every pressureless gas on a rebreather dive, so a re-parse
/// can tell that importer's guess from a role the diver chose (issue #3668).
String openCircuitGasRole(double o2Percent) =>
    o2Percent >= _decoMinO2Percent ? TankRole.deco.name : TankRole.backGas.name;

/// Role for each gas in [indices] (positions into [gasMixes]) that has no
/// transmitter: every gas on a tankless dive, or the gases left unclaimed by
/// the transmitters on one that has tank records. Keyed by gas index.
///
/// A gas whose usage the computer reported directly on the gas mix itself
/// (`dc_gasmix_t.usage`, independent of any tank/transmitter record) is
/// authoritative device data, regardless of dive mode: oxygen maps to
/// [TankRole.oxygenSupply], diluent to [TankRole.diluent]. Sidemount maps to
/// [TankRole.backGas] rather than [TankRole.sidemountLeft]/[TankRole.sidemountRight]
/// -- the flag only says the gas is on a sidemount cylinder, not which side,
/// so it cannot pick between the two.
///
/// For a dive recognized as CCR, the gases left with no reported usage are
/// the open-circuit bailout candidates and are ranked against each other
/// instead of scored in isolation:
/// 1. Bottom gas: the lowest O2 percentage among every gas of the dive with no
///    reported usage (one on a transmitter included) becomes
///    [TankRole.bailout]; a tie is broken by the higher helium percentage,
///    and a further tie gives Bailout to every still-tied gas. A gas that
///    only loses the helium tie-break gets no automatic Bailout role and
///    falls through to the next rule.
/// 2. Deco: every still-unassigned gas at or above the same 41% O2
///    threshold [_inferRole] uses for open circuit ([_decoMinO2Percent])
///    becomes [TankRole.deco].
/// 3. Stage: everything still unassigned becomes [TankRole.stage].
///
/// The ranking needs a known diluent: without one the diluent itself, often
/// the leanest gas, would be ranked as the bottom bailout (issue #1801). So a
/// CCR dive with no diluent among [gasMixes], tagged or inferred, and any other
/// recognized dive mode, keep [_inferRole]'s original single-threshold
/// heuristic for a gas with no reported usage.
Map<int, String> _inferSensorlessRoles(
  List<pigeon.GasMix> gasMixes,
  List<int> indices,
  String? diveMode,
) {
  final roles = <int, String>{};
  final unranked = <int>[];
  for (final i in indices) {
    final g = gasMixes[i];
    // Keep in step with _hasReportedUsage.
    switch (g.usage) {
      case 1: // DC_USAGE_OXYGEN
        roles[i] = TankRole.oxygenSupply.name;
      case 2: // DC_USAGE_DILUENT
        roles[i] = TankRole.diluent.name;
      case 3: // DC_USAGE_SIDEMOUNT
        roles[i] = TankRole.backGas.name;
      default:
        unranked.add(i);
    }
  }

  if (diveMode != 'ccr' || !gasMixes.any((g) => g.usage == _diluentUsage)) {
    for (final i in unranked) {
      roles[i] = _inferRole(null, gasMixes[i].o2Percent);
    }
    return roles;
  }

  if (unranked.isNotEmpty) {
    // Ranked against every gas of the dive with no reported usage, including
    // one a transmitter claimed: a bailout cylinder on its own transmitter is
    // still the bottom gas, and leaving it out would promote the leanest
    // remaining gas (say a 50% deco gas) to Bailout (review on #2318).
    final candidates = [
      for (var i = 0; i < gasMixes.length; i++)
        if (!_hasReportedUsage(gasMixes[i])) i,
    ];
    final lowestO2 = candidates
        .map((i) => gasMixes[i].o2Percent)
        .reduce((a, b) => a < b ? a : b);
    final atLowestO2 = candidates.where(
      (i) => _nearlyEqualPercent(gasMixes[i].o2Percent, lowestO2),
    );
    final highestHeAtLowestO2 = atLowestO2
        .map((i) => gasMixes[i].hePercent)
        .reduce((a, b) => a > b ? a : b);
    for (final i in atLowestO2) {
      if (unranked.contains(i) &&
          _nearlyEqualPercent(gasMixes[i].hePercent, highestHeAtLowestO2)) {
        roles[i] = TankRole.bailout.name;
      }
    }
    for (final i in unranked) {
      if (roles.containsKey(i)) continue;
      roles[i] = gasMixes[i].o2Percent >= _decoMinO2Percent
          ? TankRole.deco.name
          : TankRole.stage.name;
    }
  }

  return roles;
}

/// Whether the computer tagged [gas] with a usage that fixes its role
/// (oxygen, diluent or sidemount), taking it out of the bailout ranking.
bool _hasReportedUsage(pigeon.GasMix gas) =>
    gas.usage == 1 || gas.usage == 2 || gas.usage == 3;

/// Whether two gas percentages are the same value within floating-point
/// noise. Each of the four platform converters independently computes
/// `fraction * 100.0` from the native `dc_gasmix_t`, so two mixes the diver
/// set to the same nominal percentage can differ by a few ULPs; an exact
/// `==` would then miss a real tie in [_inferSensorlessRoles]'s bailout
/// ranking.
bool _nearlyEqualPercent(double a, double b) => (a - b).abs() < 1e-6;

/// The gas-mix index (position in [gasMixes]) for [tank], preferring the
/// computer's own link, then the gas breathed from it. Returns null when there
/// are no gas mixes, or for a CCR oxygen supply tank the computer gave no gas
/// mix of its own.
///
/// [readings] are the tank's pressure readings, [timeline] the dive's
/// [breathedGasSequence], and [drainable] says which gases may be credited
/// from them (see [_drainableGasTest]). Readings after [surfacedAt], the
/// last time below the surface, are left out.
int? _resolveTankGasIndex(
  pigeon.TankInfo tank,
  List<pigeon.ProfileSample> samples,
  List<pigeon.GasMix> gasMixes, {
  required TankReadings? readings,
  required List<BreathedGas> timeline,
  required bool Function(int gasIndex) drainable,
  required int? surfacedAt,
}) {
  if (gasMixes.isEmpty) {
    return null;
  }
  final linked = tank.gasMixIndex >= 0 && tank.gasMixIndex < gasMixes.length
      ? tank.gasMixIndex
      : null;
  // A CCR supply cylinder is never breathed the way rule 2 below measures it:
  // on the loop the active gas is always the diluent, and the oxygen
  // cylinder's pressure falls all dive long while it is active, so it came
  // out as the diluent (issue #2318). Its usage tag decides.
  switch (tank.usage) {
    case 1: // DC_USAGE_OXYGEN
      return taggedSupplyGasIndex(tank, samples, gasMixes);
    case 2: // DC_USAGE_DILUENT
      // Only when no gas is a diluent, tagged by the computer or inferred
      // (issue #1801), do the generic rules below apply.
      final diluent = taggedSupplyGasIndex(tank, samples, gasMixes);
      if (diluent != null) return diluent;
  }
  // 1. The computer's own tank->gas link, when it set one (non-Shearwater).
  //    It outranks the pressure: a stage carried but never breathed still
  //    cools in the water, and that fall would otherwise credit the bottom
  //    gas.
  if (linked != null) {
    return linked;
  }
  final clean = _cleanReadings(readings, until: surfacedAt);
  // 2. The gas breathed from this cylinder: the one during whose stretches
  //    its pressure fell the most (issue #5057). A transmitter reports all
  //    dive long, also after a switch to a gas it does not hold, so how long
  //    a gas was active says nothing about which cylinder it came from.
  final drained = _gasDrainingReadings(clean, timeline, drainable);
  if (drained != null) {
    return drained;
  }
  // 3. No fall to go by (flat or missing readings, a cylinder never
  //    breathed): the gas active when this transmitter first reported.
  final first = _firstDrainableGasDuring(clean, timeline, drainable);
  if (first != null) {
    return first;
  }
  // 4. Last resort: the dive's primary (first) mix. Never a hardcoded air
  //    default, which would mislabel an EAN dive.
  return 0;
}

/// The least a cylinder's pressure must fall during a gas's stretches of the
/// dive for that gas to count as breathed from it, in bar. Above a pressure
/// sensor's resolution; a reading's noise inside a stretch cancels out anyway,
/// since the drops of one stretch sum to its first reading minus its last.
const double _minDrainBar = 1.0;

/// Which gases a transmitter's falling pressure may credit on [parsed].
///
/// On the loop the active gas is the diluent for as long as the diver stays
/// on it, so every cylinder that cools or feeds a wing or suit then falls
/// while the diluent is active. When the computer tagged a transmitter as the
/// diluent, that fall is no evidence that another transmitter holds it: an
/// unused bailout would come out as the diluent.
///
/// [gasMixes] is [parsed]'s list with any inferred diluent tagged.
bool Function(int gasIndex) _drainableGasTest(
  pigeon.ParsedDive parsed,
  List<pigeon.GasMix> gasMixes,
) {
  final onTheLoop = parsed.diveMode == 'ccr' || parsed.diveMode == 'scr';
  if (!onTheLoop || !parsed.tanks.any((t) => t.usage == 2)) {
    return (_) => true;
  }
  return (i) => gasMixes[i].usage != 2;
}

/// [readings] in time order without the dropouts and misreads their scan
/// found (issue #2441), so a glitch never reads as a fall or a rise, and
/// without those after [until] when it is set.
List<PressureReading> _cleanReadings(TankReadings? readings, {int? until}) {
  if (readings == null) return const [];
  final glitches = readings.scan.glitchIndices;
  return [
    for (var i = 0; i < readings.readings.length; i++)
      if (!glitches.contains(i) &&
          (until == null || readings.readings[i].t <= until))
        readings.readings[i],
  ];
}

/// The gas whose stretches of the dive saw [readings] fall the most, by at
/// least [_minDrainBar]; null when no [drainable] gas did. Each step between
/// two readings counts for the gas active at the first of them. A tie goes
/// to the gas credited first.
int? _gasDrainingReadings(
  List<PressureReading> readings,
  List<BreathedGas> timeline,
  bool Function(int gasIndex) drainable,
) {
  if (timeline.isEmpty) return null;
  final drops = <int, double>{};
  final activeAt = _activeGasCursor(timeline);
  for (var k = 0; k + 1 < readings.length; k++) {
    final gas = activeAt(readings[k].t);
    if (!drainable(gas)) continue;
    drops[gas] = (drops[gas] ?? 0) + readings[k].bar - readings[k + 1].bar;
  }
  int? best;
  for (final entry in drops.entries) {
    if (entry.value >= _minDrainBar &&
        (best == null || entry.value > drops[best]!)) {
      best = entry.key;
    }
  }
  return best;
}

/// The first [drainable] gas active at one of [readings], or null when there
/// is none.
int? _firstDrainableGasDuring(
  List<PressureReading> readings,
  List<BreathedGas> timeline,
  bool Function(int gasIndex) drainable,
) {
  if (timeline.isEmpty) return null;
  final activeAt = _activeGasCursor(timeline);
  for (final reading in readings) {
    final gas = activeAt(reading.t);
    if (drainable(gas)) return gas;
  }
  return null;
}

/// A lookup of the gas active at a time, for times asked in ascending order.
/// A time before the first entry of [timeline] gets its first gas, the one
/// the dive started on.
int Function(int timeSeconds) _activeGasCursor(List<BreathedGas> timeline) {
  var at = 0;
  return (t) {
    while (at + 1 < timeline.length && timeline[at + 1].timeSeconds <= t) {
      at++;
    }
    return timeline[at].gasIndex;
  };
}

/// The gas mix a CCR supply cylinder holds by its usage tag (issue #2318), as
/// an index into [gasMixes], or null when the tag settles none.
///
/// * Oxygen (`usage == 1`): the computer's own link, else a gas mix it tagged
///   as oxygen (some computers report one without index-linking the tank,
///   caught in review on #1972). Otherwise null, and the caller applies the
///   100% O2 default (#726): Shearwater never links it and never tags a gas
///   oxygen.
/// * Diluent (`usage == 2`): the computer's own link, else the diluent
///   actually breathed ([_breathedDiluentIndex]).
/// * Any other usage: null.
///
/// Shared with the Shearwater Cloud file import, whose export gives every
/// cylinder the dive's first gas profile (issue #5933).
int? taggedSupplyGasIndex(
  pigeon.TankInfo tank,
  List<pigeon.ProfileSample> samples,
  List<pigeon.GasMix> gasMixes,
) {
  final linked = tank.gasMixIndex >= 0 && tank.gasMixIndex < gasMixes.length
      ? tank.gasMixIndex
      : null;
  switch (tank.usage) {
    case 1: // DC_USAGE_OXYGEN
      if (linked != null) return linked;
      final oxygenGasIndex = gasMixes.indexWhere((g) => g.usage == 1);
      return oxygenGasIndex >= 0 ? oxygenGasIndex : null;
    case 2: // DC_USAGE_DILUENT
      return linked ?? _breathedDiluentIndex(samples, gasMixes);
  }
  return null;
}

/// The diluent-tagged gas mix (`usage == 2`) breathed in the most samples, or
/// the first diluent-tagged one when none was breathed. Null when the computer
/// tagged no gas mix as a diluent.
///
/// Shearwater reports every enabled diluent, not only the one used, and its
/// gas list puts the open-circuit gases first, so neither "the first gas" nor
/// "the first diluent" is safe on its own.
int? _breathedDiluentIndex(
  List<pigeon.ProfileSample> samples,
  List<pigeon.GasMix> gasMixes,
) {
  bool isDiluent(int? i) =>
      i != null && i >= 0 && i < gasMixes.length && gasMixes[i].usage == 2;
  final breathed = _mostFrequent([
    for (final s in samples)
      if (isDiluent(s.gasMixIndex)) s.gasMixIndex!,
  ]);
  if (breathed != null) {
    return breathed;
  }
  final first = gasMixes.indexWhere((g) => g.usage == 2);
  return first >= 0 ? first : null;
}

/// The most frequent value in [values], or null when it is empty.
int? _mostFrequent(List<int> values) {
  final counts = <int, int>{};
  for (final value in values) {
    counts[value] = (counts[value] ?? 0) + 1;
  }
  if (counts.isEmpty) {
    return null;
  }
  // Tie -> first-seen (earliest-breathed) gas, since counts keeps insertion order.
  var bestIndex = counts.keys.first;
  var bestCount = counts[bestIndex]!;
  for (final entry in counts.entries) {
    if (entry.value > bestCount) {
      bestIndex = entry.key;
      bestCount = entry.value;
    }
  }
  return bestIndex;
}

/// The first cylinder index that cannot collide with a real tank record or a
/// per-sample tank index (used for synthesized, pressureless cylinders).
int _firstFreeIndex(pigeon.ParsedDive parsed) {
  var maxIndex = -1;
  for (final tank in parsed.tanks) {
    if (tank.index > maxIndex) {
      maxIndex = tank.index;
    }
  }
  for (final s in parsed.samples) {
    final tankIndex = s.tankIndex;
    if (tankIndex != null && tankIndex > maxIndex) {
      maxIndex = tankIndex;
    }
    final perTank = s.tankPressuresBar;
    if (perTank != null && perTank.length - 1 > maxIndex) {
      maxIndex = perTank.length - 1;
    }
  }
  return maxIndex + 1;
}

/// Every transmitter reading [sample] carries, keyed by tank index.
///
/// libdivecomputer reports one pressure per air-integrated transmitter, so a
/// sample can carry several, and `pressureBar`/`tankIndex` hold only the last
/// of them (on a Shearwater CCR, always the oxygen transmitter). Reading the
/// pair alone left every other transmitter without a reading at surfacing, so
/// the diluent kept its post-surfacing bleed-down (issue #2318).
/// `tankPressuresBar` is the complete record; the pair remains the fallback
/// for sources that never report more than one tank per sample, the same rule
/// `groupPressuresByTank` applies to the stored pressure series.
///
/// Shared with the file importers that parse raw device bytes
/// (`ParsedDiveProfileMapper.samples`), which had the same gap (issue #5931).
Map<int, double> sampleTankReadings(pigeon.ProfileSample sample) {
  final perTank = sample.tankPressuresBar;
  if (perTank != null) {
    return {
      for (var index = 0; index < perTank.length; index++)
        index: ?perTank[index],
    };
  }
  // A reading without a tank index belongs to tank 0, as in the stored series.
  final pressure = sample.pressureBar;
  return pressure != null ? {sample.tankIndex ?? 0: pressure} : const {};
}

/// Reduce libdivecomputer samples to the depth-plus-pressure points the
/// surfacing rule reads, with every transmitter the sample carries.
List<SurfacingProfilePoint> _surfacingPoints(List<pigeon.ProfileSample> s) => [
  for (final sample in s)
    SurfacingProfilePoint(
      timeSeconds: sample.timeSeconds,
      depthMeters: sample.depthMeters,
      tankPressuresBar: sampleTankReadings(sample),
    ),
];
