/// A category of gear a diver owns.
///
/// Persisted by [name] (the `equipment.type` column is text), so the order of
/// the values is free to change and new values need no migration: an older
/// build reading a newer library falls back to [other] rather than failing.
/// The declaration order is not a display order: the type dropdown and the
/// filter chips list types alphabetically by localized label (#2937), via
/// `sortEquipmentTypesByLabel`, and the gear lists use the diver's chosen
/// `EquipmentTypeOrder`.
enum EquipmentType {
  regulator('Regulator'),
  // The regulator's parts (issue #1487). A diver who swaps second stages and
  // hoses between a DIN and a yoke first stage tracks service on each part,
  // so the parts are types of their own rather than `other` with a name.
  firstStage('First Stage'),
  secondStage('Second Stage'),
  hose('Hose'),
  bcd('BCD'),
  // The backplate-and-wing rig's parts (issue #1487): the plate is what a
  // diver swaps between a wetsuit and a drysuit season.
  backplate('Backplate'),
  wing('Wing'),
  harness('Harness'),
  // Rig accessories requested in #1877. Divers had been filing them under
  // BCD, which buried the real BCDs under cam bands and pouches whenever the
  // list was filtered or grouped by type.
  tankBand('Cylinder Band'),
  weightPocket('Weight Pocket'),
  gearPocket('Gear Pocket'),
  wetsuit('Wetsuit'),
  drysuit('Drysuit'),
  // The two drysuit layers, requested in #1537. They sit next to the suits
  // because that is where a diver looks for them, and they are separate types
  // rather than `other` because their thermal rating is what moves a drysuit
  // diver's lead between a summer and a winter dive.
  undersuit('Undersuit'),
  baselayer('Base Layer'),
  // Requested in #1518 alongside the two above. It is neither of them: a rash
  // guard is worn for sun and abrasion in warm water, so it is rated in UPF
  // rather than in warmth, and a diver owns one for the reason they own a
  // baselayer for the opposite one.
  rashGuard('Rash Guard'),
  // Requested in #3108. A neoprene vest worn with a wetsuit: the hooded ice
  // vest over it or a core warmer under it. A layer rather than a second
  // suit, so a dive in a full suit and a vest still has one suit for the
  // suit statistics, the suit-thickness filter and the buoyancy history.
  vest('Vest'),
  // Requested in #5548. Neoprene shorts, pocketed tech shorts and cloth board
  // shorts, worn alone in warm water or with a suit. A layer like the vest,
  // so a dive in a full suit and shorts still has one suit; shorts_type tells
  // the kinds apart, because only the neoprene ones need lead.
  shorts('Shorts'),
  fins('Fins'),
  mask('Mask'),
  snorkel('Snorkel'),
  computer('Dive Computer'),
  transmitter('Transmitter'),
  instrument('Instrument / Gauge'),
  compass('Compass'),
  tank('Cylinder'),
  rebreather('Rebreather'),
  weights('Weights'),
  light('Light'),
  camera('Camera'),
  // Photo rig parts (issue #1487): the same strobes ride different housings.
  // #1997 completed the family, so a camera is assembled from its parts the
  // way a regulator and a BCD are. They run lens to float, roughly from the
  // camera body outwards. A port is its own type because it, not the lens,
  // is what floods and scratches, and it is swapped with the lens behind it.
  lens('Lens'),
  port('Port'),
  housing('Housing'),
  trayHandle('Tray / Handle'),
  armClamp('Arm / Clamp'),
  strobe('Strobe'),
  // A light on the rig rather than in the hand: rated and charged like a
  // dive light, but carried by the camera's arms.
  videoLight('Video Light'),
  floatArm('Float Arm / Float'),
  smb('SMB'),
  reel('Reel'),
  knife('Knife'),
  tool('Tool'),
  hood('Hood'),
  gloves('Gloves'),
  boots('Boots'),
  // Requested in #2900. Neoprene socks worn in open-heel fins or under boots
  // and thermal socks worn inside a drysuit's feet are one type, told apart
  // by sock_type the way gloves are told apart by glove_type.
  socks('Socks'),
  dpv('DPV'),
  // Requested in #2952. A bag carries gear rather than being worn, so it
  // has no place on the diver figure or in a body order, and adds no mass
  // to a dive: gear bags, rollers, mesh and dry bags alike, told apart by
  // the bag_style attribute rather than by types of their own.
  bag('Bag'),
  // Consumable parts that live inside another item (spec: equipment
  // condition intelligence). Both are children of a parent item and inherit
  // its dives from their install date.
  o2Cell('O2 Cell'),
  battery('Battery'),
  // A prepaid card of cylinder fills (issue #6093): owned and used up, never
  // worn. Each tank on a dive names the card it was filled from, so a card
  // is in no dive's gear list.
  fillCard('Fill Card'),
  other('Other');

  final String displayName;
  const EquipmentType(this.displayName);

  /// English names an older export wrote, before cylinders were called
  /// cylinders (issue #5106), that the code name does not already match:
  /// 'Tank' reads back through the `tank` fallback, 'Tank Band' needs this.
  static const Map<String, EquipmentType> legacyDisplayNames = {
    'tank band': EquipmentType.tankBand,
  };
}

/// Visibility conditions.
///
/// Legacy from v144: dives logged before measured visibility store one of
/// these buckets instead of a distance. New dives store
/// `dives.visibility_meters` and derive their adjective from the diver's
/// calibration, so the same distance can read "Good" for a cold-water diver
/// and "Moderate" for a tropical one.
///
/// [bandMinM] and [bandMaxM] record what a bucket actually means, so the UI
/// can show a legacy dive's honest range rather than guessing a point value.
///
/// [displayName] stays English on purpose: it feeds data interchange
/// (CSV/Excel export, the field extractor) where a stable, locale-independent
/// value is wanted. On-screen text goes through the formatters in
/// `dive_log/presentation/formatters/visibility_display.dart`.
enum Visibility {
  excellent('Excellent (>30m / >100ft)', 30, null),
  good('Good (15-30m / 50-100ft)', 15, 30),
  moderate('Moderate (5-15m / 15-50ft)', 5, 15),
  poor('Poor (<5m / <15ft)', null, 5),
  unknown('Unknown', null, null);

  final String displayName;

  /// Inclusive lower bound of the band in meters, or null when unbounded
  /// below.
  final double? bandMinM;

  /// Exclusive upper bound of the band in meters, or null when unbounded
  /// above.
  final double? bandMaxM;

  const Visibility(this.displayName, this.bandMinM, this.bandMaxM);
}

/// Current strength
enum CurrentStrength {
  none('None'),
  light('Light'),
  moderate('Moderate'),
  strong('Strong');

  final String displayName;
  const CurrentStrength(this.displayName);
}

/// The exposure protection worn on a dive, recorded on the dive itself
/// (issue #5144) so a rented or borrowed suit counts without a gear item.
/// Stored by [name]; the gear on the dive, when it has a suit, still says
/// what the suit was.
enum ExposureProtection {
  none('None'),
  shorty('Shorty'),
  wetsuit('Wetsuit'),
  semiDry('Semi-dry'),
  drysuit('Drysuit');

  final String displayName;
  const ExposureProtection(this.displayName);
}

/// Water type
enum WaterType {
  salt('Salt Water'),
  fresh('Fresh Water'),
  brackish('Brackish');

  final String displayName;
  const WaterType(this.displayName);
}

/// Water type for the dive planner. Logged dives still use [WaterType],
/// which includes brackish; the planner offers salt, fresh, or a custom
/// salinity instead.
enum PlannerWaterType { salt, fresh, custom }

/// Marine life categories
enum SpeciesCategory {
  fish('Fish'),
  shark('Shark'),
  ray('Ray'),
  mammal('Mammal'),
  turtle('Turtle'),
  invertebrate('Invertebrate'),
  coral('Coral'),
  plant('Plant/Algae'),
  other('Other');

  final String displayName;
  const SpeciesCategory(this.displayName);
}

/// The category of work a maintenance record represents (what kind of job it
/// was), as distinct from the service type it fulfills, which is the
/// user-extensible ServiceKind catalog. Renamed from ServiceType in v160:
/// the catalog owns the words "service type" in the UI.
enum ServiceCategory {
  annual('Annual Service'),
  repair('Repair'),
  inspection('Inspection'),
  overhaul('Overhaul'),
  replacement('Part Replacement'),
  cleaning('Cleaning'),
  calibration('Calibration'),
  // A firmware update (issue #5104): not a service, so it never moves the
  // item's last service date. Older builds read it as `other`.
  firmwareUpdate('Firmware Update'),
  warranty('Warranty Service'),
  recall('Recall/Safety'),
  other('Other');

  final String displayName;
  const ServiceCategory(this.displayName);
}

/// Current direction
enum CurrentDirection {
  north('North'),
  northEast('North-East'),
  east('East'),
  southEast('South-East'),
  south('South'),
  southWest('South-West'),
  west('West'),
  northWest('North-West'),
  variable('Variable'),
  none('None');

  final String displayName;
  const CurrentDirection(this.displayName);
}

/// Entry/exit method for dives
enum EntryMethod {
  shore('Shore Entry'),
  boat('Boat Entry'),
  backRoll('Back Roll'),

  /// Rolling forward off the tube of a RIB (#2927).
  frontRoll('Front Roll'),
  giantStride('Giant Stride'),
  seatedEntry('Seated Entry'),
  ladder('Ladder'),
  platform('Platform'),
  jetty('Jetty/Dock'),
  other('Other');

  final String displayName;
  const EntryMethod(this.displayName);
}

/// Equipment status
///
/// Stored by [name] in a TEXT column, so declaration order only sets the
/// order of the status dropdown and filter chips.
enum EquipmentStatus {
  active('Active'),

  /// Usable gear on the shelf rather than in the dive rotation, such as a
  /// spare hose or O-ring kit (#1803). Still listed, serviced and reminded
  /// like active gear; only the dive gear pickers leave it out.
  spare('Spare'),

  /// Gear the diver dives but does not own: rented, borrowed or tried
  /// (#5838, #3326). Its isActive says whether they keep it with their own
  /// gear: on, the gear list, pickers, sets and trips offer it; off, only the
  /// dive's own pickers do. Either way it counts on the dives it was on, and
  /// is out of every surface that maintains gear or accounts for owning it:
  /// service clocks and reminders, location, purchase and value, the
  /// ownership reports and condition findings. "I own it now" turns it into
  /// active gear.
  ///
  /// The name is what is stored and synced, so it stays `rental`.
  rental('Not Owned'),
  needsService('Needs Service'),
  inService('In Service'),
  retired('Retired'),
  sold('Sold'),
  loaned('Loaned Out'),
  lost('Lost'),

  /// Gear the diver wants to buy (#2025). Not owned yet, so it is stored
  /// with isActive=false like Sold and kept out of every owned-gear surface:
  /// the active list, pickers, sets, service clocks, statistics and totals.
  /// "Mark as purchased" turns it into active gear.
  wanted('Wanted');

  final String displayName;
  const EquipmentStatus(this.displayName);
}

/// A diver's sex, as the body fat estimate of the weight prediction needs
/// it (issue #4525). Optional everywhere: null means not given.
enum DiverSex { female, male }

/// Weight type
enum WeightType {
  belt('Weight Belt'),
  integrated('Integrated Weights'),
  ankleWeights('Ankle Weights'),
  trimWeights('Trim Weights'),
  backplate('Backplate Weights'),
  mixed('Mixed/Combined');

  final String displayName;
  const WeightType(this.displayName);
}

/// Which side of the diver a weight is carried on (issue #5028), for the
/// trim figure's roll. A weight with no side is carried on both sides,
/// split evenly, which is how every weight logged before v407 reads.
enum WeightSide { left, right }

/// The [WeightSide] a stored `dive_weights.side` names, or null for both
/// sides or a value this version does not know.
WeightSide? weightSideFromName(String? name) =>
    WeightSide.values.where((s) => s.name == name).firstOrNull;

/// Post-dive weighting feedback: was the carried weight right? (v104)
///
/// Turns raw weight history into corrected training data for the weight
/// prediction engine.
enum WeightingFeedback {
  correct('Felt right'),
  overweighted('Overweighted'),
  underweighted('Underweighted');

  final String displayName;
  const WeightingFeedback(this.displayName);
}

/// Tank role/purpose during a dive
enum TankRole {
  backGas('Back Gas'),

  /// A manifolded pair logged as one cylinder with the combined volume
  /// (issue #3374).
  twinSet('Twin Set'),

  /// The Avelo Dive System's cylinder, logged by a Shearwater in Avelo mode
  /// (issue #4657). The diver breathes from it, but pumps water into it for
  /// buoyancy, which squeezes the gas and raises its pressure: see
  /// [pressureMeasuresGasUse].
  hydrotank('Hydrotank'),
  stage('Stage'),
  deco('Deco'),
  bailout('Bailout'),
  sidemountLeft('Sidemount Left'),
  sidemountRight('Sidemount Right'),
  pony('Pony'),
  diluent('Diluent'), // CCR diluent tank
  oxygenSupply('O₂ Supply'), // CCR oxygen supply cylinder

  /// A drysuit's inflation bottle, often argon (issue #4243). Not breathing
  /// gas: see [isBreathingGas].
  suitInflation('Suit Inflation'),

  /// Gas fed down a hose from a compressor or bank on the surface (issue
  /// #5753): hookah, cage, sponge and commercial surface-supplied diving.
  /// Breathed like back gas, but not a cylinder: see [isCylinder] and
  /// [pressureMeasuresGasUse].
  surfaceSupply('Surface Supply');

  final String displayName;
  const TankRole(this.displayName);

  /// Whether a cylinder in this role holds gas the diver breathes. Only a
  /// suit inflation bottle does not, and every breathing gas calculation
  /// (consumption, deco, oxygen exposure, plans, statistics) leaves it out
  /// while the dive still lists it (issue #4243).
  bool get isBreathingGas => this != TankRole.suitInflation;

  /// Whether a cylinder in this role holds the gas a dive is named after,
  /// its bottom gas (issue #5510): every role but the ones carried for part
  /// of the dive (stage, deco, bailout, pony), a rebreather's oxygen supply
  /// and a suit inflation bottle. On a CCR dive only the diluent is bottom
  /// gas; `DiveGasClass.of` applies that.
  bool get isBottomGas => !const {
    TankRole.stage,
    TankRole.deco,
    TankRole.bailout,
    TankRole.pony,
    TankRole.oxygenSupply,
    TankRole.suitInflation,
  }.contains(this);

  /// Whether a fall in this cylinder's pressure is gas the diver used, so
  /// SAC, gas used, gas time remaining and the totals built on them may read
  /// it. False for a suit inflation bottle, which is not breathed, and for an
  /// Avelo Hydrotank, whose pressure rises and falls with the water pumped
  /// in (issue #4657). A Hydrotank still holds breathing gas: deco, oxygen
  /// exposure and gas switches keep it through [isBreathingGas]; only the
  /// pressure-based consumption leaves its pressures out, as unmeasured.
  /// False too for a surface supply hose (issue #5753), whose gas use no
  /// pressure records.
  bool get pressureMeasuresGasUse => !const {
    TankRole.suitInflation,
    TankRole.hydrotank,
    TankRole.surfaceSupply,
  }.contains(this);

  /// Breathed, but its pressure is not the gas used: an Avelo Hydrotank
  /// (issue #4657) or a surface supply hose (issue #5753). A dive that
  /// breathes one has no whole-dive or range rate. Only a Hydrotank's
  /// pressure rises and falls with water; a site about that water names
  /// [TankRole.hydrotank] itself.
  bool get isUnmeasuredBreathingGas =>
      isBreathingGas && !pressureMeasuresGasUse;

  /// Whether this role is a physical cylinder (issue #5753). False only for
  /// a surface supply hose, which has no size, material, pressures, place
  /// on the diver, gear record or transmitter. Every site about the
  /// cylinder itself (the editor's size fields, the cylinder figure, trim,
  /// the gear figure, gear matching, transmitters) asks this.
  bool get isCylinder => this != TankRole.surfaceSupply;

  /// Whether a plan may hold a cylinder in this role: breathed, and a
  /// cylinder the planner can size gas from (issue #5753).
  bool get isPlannable => isBreathingGas && isCylinder;

  /// The role stored as [name], or back gas for null or a name this build
  /// does not know (a newer peer's role), the fallback every tolerant reader
  /// of a stored role uses.
  static TankRole fromName(String? name) {
    for (final role in values) {
      if (role.name == name) return role;
    }
    return TankRole.backGas;
  }
}

/// Where a cylinder's [TankRole] came from when no person chose it (issue
/// #2595). Stored by name in `dive_tanks.role_source`; null means the diver
/// or the transmitter registry set the role, or nothing more is known.
enum TankRoleSource {
  /// The dive computer derived the role from the name the diver gave the
  /// transmitter: in its CCR modes a Shearwater reads a name starting with
  /// "O" as the oxygen supply and one starting with "D" as the diluent. The
  /// name is free text nothing checks, so a bailout named "OC" becomes the
  /// oxygen supply. Unconfirmed until the diver registers the transmitter or
  /// sets the role.
  transmitterName,

  /// The dive computer's sidemount stand-in setting (issue #5484): the
  /// computer has no sidemount mode, so the diver logged one gas under a
  /// stand-in second mix, and the setting made the pair Sidemount Left and
  /// Right. A re-parse sets it again while the setting is on and takes it
  /// back when it is off. Not a guess, so never shown as unconfirmed.
  sidemountStandIn;

  /// The source stored as [name], or null for null or an unknown value
  /// (a newer peer's source this build does not know is treated as none).
  static TankRoleSource? fromName(String? name) {
    for (final source in values) {
      if (source.name == name) return source;
    }
    return null;
  }
}

/// Tank construction material
enum TankMaterial {
  aluminum('Aluminum'),
  steel('Steel'),
  carbonFiber('Carbon Fiber');

  final String displayName;
  const TankMaterial(this.displayName);
}

/// Dive mode (open circuit, closed circuit rebreather, semi-closed)
enum DiveMode {
  oc('Open Circuit'),
  ccr('Closed Circuit Rebreather'),
  scr('Semi-Closed Rebreather'),
  gauge('Gauge');

  final String displayName;
  const DiveMode(this.displayName);

  /// Short code for database storage
  String get code => name;

  /// Parse from database value
  static DiveMode fromCode(String code) {
    return DiveMode.values.firstWhere(
      (e) => e.code == code,
      orElse: () => DiveMode.oc,
    );
  }
}

/// How much confidence downstream exposure analysis can place in a recording.
///
/// `nonExposure` is reserved for a demonstrably synthetic or non-diver
/// pressure record (for example, a bench pressure test). `uncertainExposure`
/// is deliberately different: the diver may have experienced the exposure,
/// but the recording is incomplete or corrupt, so consumers must not replace
/// it with a safe zero.
enum DiveRecordingValidity { valid, nonExposure, uncertainExposure }

/// Semi-Closed Rebreather type
enum ScrType {
  cmf('Constant Mass Flow', 'CMF'),
  pascr('Passive Addition', 'PASCR'),
  escr('Electronically Controlled', 'ESCR');

  final String displayName;
  final String shortName;
  const ScrType(this.displayName, this.shortName);

  /// Short code for database storage
  String get code => name;

  /// Parse from database value
  static ScrType? fromCode(String? code) {
    if (code == null) return null;
    return ScrType.values.firstWhere(
      (e) => e.code == code,
      orElse: () => ScrType.cmf,
    );
  }
}

/// Profile event types (markers on dive profile)
enum ProfileEventType {
  ascentStart('Ascent Start', 'info'),
  safetyStopStart('Safety Stop Start', 'info'),
  safetyStopEnd('Safety Stop End', 'info'),
  decoStopStart('Deco Stop Start', 'info'),
  decoStopEnd('Deco Stop End', 'info'),
  gasSwitch('Gas Switch', 'info'),
  maxDepth('Max Depth', 'info'),
  ascentRateWarning('Ascent Rate Warning', 'warning'),
  ascentRateCritical('Ascent Rate Critical', 'alert'),
  decoViolation('Deco Violation', 'alert'),
  missedStop('Missed Deco Stop', 'alert'),
  lowGas('Low Gas Warning', 'warning'),
  cnsWarning('CNS Warning', 'warning'),
  cnsCritical('CNS Critical', 'alert'),
  ppO2High('High ppO2', 'warning'),
  ppO2Low('Low ppO2', 'warning'),
  // The computer's own "no-deco time is running low" and "this dive now
  // needs deco" notices (Suunto Warning NoDecoTime / State Ndl exceeded).
  lowNoDecoTime('Low No-Deco Time', 'warning'),
  decompressionDive('Decompression Dive', 'info'),
  setpointChange('Setpoint Change', 'info'),
  bookmark('Bookmark', 'info'),
  alert('Alert', 'alert'),
  note('Note', 'info'),
  // A passage of the dive's Notes pinned to a time (#4109). Always
  // user-authored; its words are the Notes link text, cached in description.
  annotation('Annotation', 'info');

  final String displayName;
  final String defaultSeverity; // 'info', 'warning', 'alert'

  const ProfileEventType(this.displayName, this.defaultSeverity);

  /// Get icon for this event type
  String get iconName {
    switch (this) {
      case ProfileEventType.ascentStart:
        return 'arrow_upward';
      case ProfileEventType.safetyStopStart:
      case ProfileEventType.safetyStopEnd:
        return 'pause_circle';
      case ProfileEventType.decoStopStart:
      case ProfileEventType.decoStopEnd:
      case ProfileEventType.decompressionDive:
        return 'stop_circle';
      case ProfileEventType.gasSwitch:
        return 'swap_horiz';
      case ProfileEventType.maxDepth:
        return 'vertical_align_bottom';
      case ProfileEventType.ascentRateWarning:
      case ProfileEventType.ascentRateCritical:
        return 'speed';
      case ProfileEventType.decoViolation:
      case ProfileEventType.missedStop:
        return 'dangerous';
      case ProfileEventType.lowGas:
        return 'diving_scuba_tank';
      case ProfileEventType.cnsWarning:
      case ProfileEventType.cnsCritical:
        return 'air';
      case ProfileEventType.ppO2High:
      case ProfileEventType.ppO2Low:
        return 'warning';
      case ProfileEventType.lowNoDecoTime:
        return 'timer';
      case ProfileEventType.setpointChange:
        return 'tune';
      case ProfileEventType.bookmark:
        return 'bookmark';
      case ProfileEventType.alert:
        return 'notification_important';
      case ProfileEventType.note:
        return 'note';
      case ProfileEventType.annotation:
        return 'push_pin';
    }
  }
}

/// Event severity levels.
///
/// Declaration order matters: [index] is used for severity comparison
/// (higher index = more severe). Do not reorder without checking usages.
enum EventSeverity {
  info('Info'),
  warning('Warning'),
  alert('Alert');

  final String displayName;
  const EventSeverity(this.displayName);
}

/// Ascent rate category for coloring
enum AscentRateCategory {
  safe('Safe', 'green'),
  warning('Warning', 'yellow'),
  danger('Danger', 'red');

  final String displayName;
  final String colorName;
  const AscentRateCategory(this.displayName, this.colorName);

  /// Get category from ascent rate in m/min
  static AscentRateCategory fromRate(double rateMetersPerMin) {
    final absRate = rateMetersPerMin.abs();
    if (absRate <= 9.0) return AscentRateCategory.safe;
    if (absRate <= 12.0) return AscentRateCategory.warning;
    return AscentRateCategory.danger;
  }
}

/// Trip type classification
enum TripType {
  shore('Shore'),
  liveaboard('Liveaboard'),
  resort('Resort'),
  dayTrip('Day Trip');

  final String displayName;
  const TripType(this.displayName);

  static TripType fromName(String name) {
    return TripType.values.firstWhere(
      (e) => e.name == name,
      orElse: () => TripType.shore,
    );
  }
}

/// Itinerary day type for liveaboard trips
enum DayType {
  diveDay('Dive Day'),
  seaDay('Sea Day'),
  portDay('Port Day'),
  embark('Embark'),
  disembark('Disembark'),

  /// A land trip's first and last day: getting there and back (#2845).
  travel('Travel'),

  /// A day planned at no dives (#2658).
  rest('Rest');

  final String displayName;
  const DayType(this.displayName);

  static DayType fromName(String name) {
    return DayType.values.firstWhere(
      (e) => e.name == name,
      orElse: () => DayType.diveDay,
    );
  }
}

/// Cloud cover conditions
enum CloudCover {
  clear('Clear'),
  partlyCloudy('Partly Cloudy'),
  mostlyCloudy('Mostly Cloudy'),
  overcast('Overcast');

  final String displayName;
  const CloudCover(this.displayName);
}

/// Precipitation type
enum Precipitation {
  none('None'),
  drizzle('Drizzle'),
  lightRain('Light Rain'),
  rain('Rain'),
  heavyRain('Heavy Rain'),
  snow('Snow'),
  sleet('Sleet'),
  hail('Hail');

  final String displayName;
  const Precipitation(this.displayName);
}

/// Weather that is neither cloud cover nor precipitation (issue #5578). A
/// dive holds any combination of these, or none. The declaration order is
/// the order they are stored and shown in.
enum WeatherCondition {
  fog('Fog'),
  haze('Haze'),
  storm('Storm'),
  thunderstorm('Thunderstorm');

  final String displayName;
  const WeatherCondition(this.displayName);
}

/// Source of weather data
enum WeatherSource {
  manual('Manual'),
  openMeteo('Open-Meteo');

  final String displayName;
  const WeatherSource(this.displayName);
}

/// Provenance of a [ProfileEvent]. Used for source-aware merge rules and
/// diagnostic display.
///
/// Members are ordered so that the default (`imported`) comes first. This
/// matters because the Drift `source` column has a DB-level default of
/// `'imported'`, and `EventSource.values.first.name` would produce the
/// default-equivalent if any future code uses it.
enum EventSource {
  /// Came from outside the app: file import (SSRF, UDDF) or native DC download.
  imported,

  /// Auto-detected by in-app analysis (ascent rate, CNS, ppO2 thresholds, etc.).
  computed,

  /// User-authored in the app (bookmarks, notes).
  user,
}
