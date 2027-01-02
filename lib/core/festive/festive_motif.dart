/// A festival or ocean day the app marks in its animated header.
///
/// The order is the precedence: when two fall on the same day only the first
/// is shown. It follows the rough number of people behind each festival, so
/// one is never picked over another by taste.
enum FestiveMotif {
  newYear,
  christmas,
  easter,
  eidAlFitr,
  eidAlAdha,
  lunarNewYear,
  diwali,
  midAutumn,
  orthodoxChristmas,
  orthodoxEaster,
  hanukkah,
  oceanDay,
  marineDay;

  /// Whether the day differs from country to country, by the sighting of the
  /// moon or the local calendar, so that the app can only say "these days"
  /// and not "today".
  bool get isApproximate =>
      this == eidAlFitr || this == eidAlAdha || this == diwali;

  /// The days of the sea, when a shark comes for the logo.
  bool get isSea => this == oceanDay || this == marineDay;

  /// The days it snows, also on the logo.
  bool get isSnowy => this == christmas || this == orthodoxChristmas;
}
