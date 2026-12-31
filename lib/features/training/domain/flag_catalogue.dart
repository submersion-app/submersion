/// The groups of the flags and shapes reference, in the order the screen
/// shows them.
enum FlagGroup { diveFlags, boatSignals, codeFlags, beachFlags }

/// One entry of the flags and shapes reference: a flag, day shape or set of
/// lights a diver may need to recognise. Its words live in the app's
/// translations and its artwork in [assetPath]; the entry holds only what
/// ties them together.
class FlagEntry {
  const FlagEntry(
    this.id,
    this.group, {
    this.regional = false,
    this.seenAtNight = false,
  });

  /// Names the entry's artwork and, in camel case, its translation keys.
  final String id;

  final FlagGroup group;

  /// Whether its meaning, or whether it is used at all, differs by country,
  /// so its card says where it applies.
  final bool regional;

  /// Whether it is seen at night, so its artwork sits on a dark plate.
  final bool seenAtNight;

  /// The entry's artwork. Credits for each one are in
  /// `assets/licenses/flag_illustrations.txt`.
  String get assetPath => 'assets/flags/$id.png';
}

/// Every entry, grouped, in on-screen order. Sources for each meaning:
/// International Code of Signals (Alpha and the code flags), COLREGS Rule 27
/// (Alpha on a dive boat, the day shape and the lights), US state boating law
/// such as Florida Statutes section 327.331 (the diver-down flag), and the
/// RNLI and the United States Lifesaving Association (beach flags).
const List<FlagEntry> kFlagCatalogue = [
  FlagEntry('alpha', FlagGroup.diveFlags),
  FlagEntry('diver_down', FlagGroup.diveFlags, regional: true),
  FlagEntry('day_shape', FlagGroup.boatSignals),
  FlagEntry('night_lights', FlagGroup.boatSignals, seenAtNight: true),
  FlagEntry('oscar', FlagGroup.codeFlags),
  FlagEntry('victor', FlagGroup.codeFlags),
  FlagEntry('whiskey', FlagGroup.codeFlags),
  FlagEntry('november_charlie', FlagGroup.codeFlags),
  FlagEntry('beach_red_yellow', FlagGroup.beachFlags, regional: true),
  FlagEntry('beach_red', FlagGroup.beachFlags, regional: true),
  FlagEntry('beach_double_red', FlagGroup.beachFlags, regional: true),
  FlagEntry('beach_yellow', FlagGroup.beachFlags, regional: true),
  FlagEntry('beach_chequered', FlagGroup.beachFlags, regional: true),
  FlagEntry('beach_purple', FlagGroup.beachFlags, regional: true),
];

/// [group]'s entries, in on-screen order.
List<FlagEntry> flagsIn(FlagGroup group) =>
    kFlagCatalogue.where((e) => e.group == group).toList();
