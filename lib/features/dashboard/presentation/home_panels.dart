/// Every panel the Home dashboard can show.
///
/// [name] is the stable id stored in the diver's panel order and hidden set,
/// so a value is never renamed. The eight names shared with the retired
/// `HomeCardType` (quickActions, waitingForDownload, preDive, activeCourses,
/// recentDives, photoRibbon, recentSitesMap, onThisDay) are kept exactly: the
/// first run of the new Home reads the old hidden-card set by these names.
enum HomePanelType {
  keyNumbers,

  /// The original Quick Actions card (issue #5003), off in every preset.
  quickActions,
  waitingForDownload,
  preDive,
  activeCourses,
  activityCalendar,
  recentOutings,
  gearService,
  comingDue,
  nextTrip,
  latestProfile,
  latestVsAverage,
  recentDives,
  sacTrend,
  depthMix,
  divesPerMonth,
  gasMix,
  diveTypes,
  topSites,
  topBuddies,
  speciesSeen,
  photoRibbon,
  recentSitesMap,
  onThisDay,

  /// The diver passport's certifications, off in every preset.
  passport,
}

/// The tiles inside the key numbers panel, in the order they show. [name]
/// is stored in the hidden tile set, so a value is never renamed; the order
/// is free to change.
enum HomeKeyNumber {
  dives,
  timeUnder,
  lastDive,
  avgSac,
  species,
  nextTrip,
  deepestThisYear,
  avgDepth,
}

/// Tiles a diver sees switched off until they turn them on. Neither depth
/// tile is a headline by default: depth is not a score to chase.
const Set<HomeKeyNumber> defaultHiddenKeyNumbers = {
  HomeKeyNumber.deepestThisYear,
  HomeKeyNumber.avgDepth,
};

/// How wide a panel is, as a share of a desktop row. The units each class
/// takes at each width tier live in `home_layout.dart`.
///
/// The two small classes differ only on a phone: a small chart can sit two
/// across there, while a small list of named items needs the full width.
enum HomePanelWidth { sChart, sList, m, l, xl }

/// The most a panel's row grows to, fixed per class. A row of lists closes
/// up under the tallest of them; a chart fills it (issue #5818).
///
/// [extraTall] fits the Quick Actions card's seven stacked buttons. It stays
/// last: a row takes its tallest panel's height by index.
enum HomePanelHeight { short, medium, tall, extraTall }

class HomePanelSpec {
  final HomePanelWidth width;
  final HomePanelHeight height;

  /// Shown only once its data resolves to something worth showing; such
  /// panels always form a row of their own (see `packHomeRows`).
  final bool conditional;

  /// Takes the height of all its content instead of stopping at [height].
  /// Only for a full-width panel: it would stretch any other beside it.
  final bool growsWithContent;

  const HomePanelSpec(
    this.width,
    this.height, {
    this.conditional = false,
    this.growsWithContent = false,
  });
}

HomePanelSpec homePanelSpec(HomePanelType type) => switch (type) {
  HomePanelType.keyNumbers => const HomePanelSpec(
    HomePanelWidth.xl,
    HomePanelHeight.short,
  ),
  HomePanelType.quickActions => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.extraTall,
  ),
  HomePanelType.waitingForDownload => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.short,
    conditional: true,
  ),
  HomePanelType.preDive => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.short,
    conditional: true,
  ),
  HomePanelType.activeCourses => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.short,
    conditional: true,
  ),
  HomePanelType.activityCalendar => const HomePanelSpec(
    HomePanelWidth.l,
    HomePanelHeight.medium,
  ),
  HomePanelType.recentOutings => const HomePanelSpec(
    HomePanelWidth.l,
    HomePanelHeight.tall,
  ),
  HomePanelType.gearService => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
  ),
  HomePanelType.comingDue => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
  ),
  HomePanelType.nextTrip => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
    conditional: true,
  ),
  HomePanelType.latestProfile => const HomePanelSpec(
    HomePanelWidth.m,
    HomePanelHeight.tall,
  ),
  HomePanelType.latestVsAverage => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
  ),
  HomePanelType.recentDives => const HomePanelSpec(
    HomePanelWidth.m,
    HomePanelHeight.medium,
  ),
  HomePanelType.sacTrend => const HomePanelSpec(
    HomePanelWidth.m,
    HomePanelHeight.medium,
  ),
  HomePanelType.depthMix => const HomePanelSpec(
    HomePanelWidth.sChart,
    HomePanelHeight.medium,
  ),
  HomePanelType.divesPerMonth => const HomePanelSpec(
    HomePanelWidth.sChart,
    HomePanelHeight.medium,
  ),
  HomePanelType.gasMix => const HomePanelSpec(
    HomePanelWidth.sChart,
    HomePanelHeight.medium,
  ),
  HomePanelType.diveTypes => const HomePanelSpec(
    HomePanelWidth.sChart,
    HomePanelHeight.medium,
  ),
  HomePanelType.topSites => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
  ),
  HomePanelType.topBuddies => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
  ),
  HomePanelType.speciesSeen => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
    conditional: true,
  ),
  HomePanelType.photoRibbon => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
    conditional: true,
  ),
  HomePanelType.recentSitesMap => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
    conditional: true,
  ),
  HomePanelType.onThisDay => const HomePanelSpec(
    HomePanelWidth.sList,
    HomePanelHeight.medium,
    conditional: true,
  ),
  HomePanelType.passport => const HomePanelSpec(
    HomePanelWidth.xl,
    HomePanelHeight.medium,
    conditional: true,
    growsWithContent: true,
  ),
};
