/// Things worth telling the diver about an import that still succeeded.
///
/// Distinct from a failure: the dives were imported, but something the diver
/// might expect did not come across. Reported once per kind with a count, so a
/// batch of twenty files does not produce twenty identical rows.
///
/// Declared in display order, data loss first: the summary lists notices in
/// this order whatever order the files produced them in.
enum ImportNoticeKind {
  /// Dives in the file could not be read and were left out. [ImportNotice.count]
  /// is the number of skipped dives, which were never imported.
  divesSkipped,

  /// Rows of a CSV file that were not imported because their date could not
  /// be read (issue #1828). [ImportNotice.count] is the number of rows and
  /// [ImportNotice.rowNumbers] lists them.
  unreadableDates,

  /// Profile data missing or unreadable, so the affected dives have no depth
  /// profile. [ImportNotice.count] is the number of imported dives affected.
  profileUnreadable,

  /// MacDive stored profiles Submersion cannot decode; its XML export carries
  /// readable ones. [ImportNotice.count] is the number of imported dives
  /// affected.
  macdiveProfileUndecodable,

  /// This platform could not decode the dive computer data, so the affected
  /// dives have no depth profile. [ImportNotice.count] is the number of
  /// imported dives affected.
  profileUndecodableOnPlatform,

  /// Dives with MacDive's own profile whose dive computer log was kept too,
  /// because this platform could not decode it. [ImportNotice.count] is the
  /// number of imported dives affected.
  macdiveLogKept,

  /// No tank pressure in the source, so gas consumption and SAC are
  /// unavailable. [ImportNotice.count] is the number of imported dives
  /// affected.
  noTankPressure,

  /// A downloaded tank carried a transmitter serial with no registry entry,
  /// so size and role came from the default preset rather than the diver's
  /// own cylinder (issue #1365). [ImportNotice.count] is the number of
  /// imported dives affected.
  unknownTransmitter,

  /// A downloaded cylinder took its oxygen or diluent role from the name the
  /// diver gave its unassigned transmitter, which nothing checks (issue
  /// #2595). [ImportNotice.count] is the number of imported dives affected.
  transmitterNameRoles,

  /// A downloaded dive's transmitters sit on cylinder configurations, but no
  /// configuration fits the dive, or more than one does (issue #5323), so
  /// nothing set its cylinders up: the diver picks one on the dive.
  /// [ImportNotice.count] is the number of imported dives affected.
  noConfigurationFits,

  /// "Connect and download" on a hand-added Dive Computer item found a device
  /// another item already stands for (issue #3676). Its dives went to that
  /// item, and this one was left as it was. [ImportNotice.targetId] is the
  /// other item.
  deviceBelongsToOtherItem,

  /// Auto-mapped CSV columns left out because another column already fills
  /// the same field. [ImportNotice.names] lists the columns.
  columnsNotImported,

  /// CSV values that could not be converted and were left blank.
  /// [ImportNotice.count] is the number of values.
  valuesNotConverted,

  /// CSV rows whose oxygen and helium came to more than 100 %, so helium was
  /// reduced (issue #4007). [ImportNotice.count] is the number of imported
  /// dives affected and [ImportNotice.rowNumbers] lists their rows.
  gasMixesCapped,

  /// Photo references with no file name, which could not be linked.
  /// [ImportNotice.count] is the number of photos.
  photosSkipped,

  /// Pictures stored inside a logbook file that Submersion has nowhere to
  /// keep, such as gear photos and site maps. [ImportNotice.count] is the
  /// number of pictures.
  logbookImagesNotImported,

  /// Trips with no dates and no dated dives, so they could not be saved.
  /// [ImportNotice.names] lists the trips.
  tripsNotImported,

  /// A MacDive XML file carries no certifications or equipment service
  /// records, because MacDive leaves both out of its XML export.
  macdiveXmlOmitsCertsAndService,

  /// MacDive logbooks are saved searches, so none were imported.
  /// [ImportNotice.names] lists the logbooks.
  macdiveLogbooksNotImported,

  /// Dives that pointed at a dive site the source file never described, so
  /// they were imported with no site. [ImportNotice.count] is the number of
  /// imported dives affected.
  sitesUnresolved,

  /// MacDive dives with no readable stored time zone and no site GPS
  /// position, so their times were read in the importing device's zone and
  /// may be off. [ImportNotice.count] is the number of imported dives
  /// affected.
  macdiveDeviceTimeZone,

  /// A remote source's gear list could not be fetched, so no gear was
  /// imported. [ImportNotice.count] is always 1.
  gearUnavailable,

  /// A remote source's certification list could not be fetched.
  /// [ImportNotice.count] is always 1.
  certificationsUnavailable,

  /// A remote source could not list some dives' photos, so those photos
  /// were not imported. [ImportNotice.count] is the number of dives.
  photoListingsUnavailable,

  /// Photos a remote source listed without a usable link, so they were not
  /// imported. [ImportNotice.count] is the number of photos.
  photosWithoutLink,

  /// Photos a remote source listed that could not be downloaded or saved
  /// at import time. [ImportNotice.count] is the number of photos. Appended
  /// by the adapter after the grouped parser notices, like
  /// [diveNumberConflict].
  photosNotDownloaded,

  /// With "Retain source dive numbers" on, an imported dive kept a number
  /// that another dive in the log already uses. The number is kept as the
  /// diver asked rather than silently changed, so the diver is told instead
  /// (issue #1832). [ImportNotice.count] is the number of imported dives
  /// affected. Declared last because adapters append it after the grouped
  /// parser notices.
  diveNumberConflict;

  /// Whether the notice reports dives that did not import. Such a notice is
  /// shown even when the run imported nothing, since the missing dives are
  /// exactly what the diver needs to hear about.
  bool get reportsMissingDives =>
      this == divesSkipped || this == unreadableDates;

  /// Whether [ImportNotice.rowNumbers] lists the rows the notice is about.
  bool get listsRows => this == unreadableDates || this == gasMixesCapped;

  /// Whether [ImportNotice.count] counts imported dives, and so can never
  /// exceed the number of dives the run imported.
  bool get countsImportedDives => switch (this) {
    profileUnreadable ||
    macdiveProfileUndecodable ||
    profileUndecodableOnPlatform ||
    macdiveLogKept ||
    noTankPressure ||
    unknownTransmitter ||
    transmitterNameRoles ||
    noConfigurationFits ||
    sitesUnresolved ||
    macdiveDeviceTimeZone ||
    gasMixesCapped ||
    diveNumberConflict => true,
    divesSkipped ||
    unreadableDates ||
    deviceBelongsToOtherItem ||
    columnsNotImported ||
    valuesNotConverted ||
    photosSkipped ||
    logbookImagesNotImported ||
    tripsNotImported ||
    macdiveXmlOmitsCertsAndService ||
    macdiveLogbooksNotImported ||
    gearUnavailable ||
    certificationsUnavailable ||
    photoListingsUnavailable ||
    photosWithoutLink ||
    photosNotDownloaded => false,
  };
}

/// One grouped notice for the import summary screen.
class ImportNotice {
  /// Which notice this is; drives the localized wording in the summary.
  final ImportNoticeKind kind;

  /// How many items the notice covers; what an item is depends on [kind].
  final int count;

  /// Names the notice lists, such as divers or logbooks; empty for kinds that
  /// list none.
  final List<String> names;

  /// Spreadsheet rows (header = row 1) the notice is about, in order, for the
  /// kinds where [ImportNoticeKind.listsRows] is true.
  final List<int> rowNumbers;

  /// The record the notice's action opens, for kinds that have one.
  final String? targetId;

  const ImportNotice({
    required this.kind,
    required this.count,
    this.names = const [],
    this.rowNumbers = const [],
    this.targetId,
  });
}
