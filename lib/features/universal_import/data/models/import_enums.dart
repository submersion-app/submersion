/// File format types that can be detected by the universal import wizard.
enum ImportFormat {
  csv,
  // Submersion's own CSV exports (issue #1813): self-describing, so they
  // skip Map Fields and parse like UDDF.
  submersionDivesCsv,
  submersionSitesCsv,
  submersionEquipmentCsv,
  submersionFillsCsv,
  uddf,
  macdiveXml,
  macdiveSqlite,
  subsurfaceXml,
  divingLogXml,
  divingLogSqlite,

  /// DiveMate's `.ddb` logbook: Diving Log's SQLite schema, written by
  /// DiveMate (#3110).
  diveMateDdb,
  suuntoSml,
  suuntoDm5,
  fit,
  shearwaterDb,
  scubapro,
  danDl7,
  ratioXml,
  sqlite,

  /// A Seacraft ENC / ENC3 / ENC3-PRO navigation console log (spec
  /// 2026-09-10-underwater-nav-track-design.md). Deliberately
  /// `isSupported == false`: this is a measured underwater route, not a
  /// dive log, so the dive parser registry never sees it -- detection hands
  /// it to `NavTrackImportReviewPage` instead of the universal import
  /// pipeline.
  navTrack,

  /// A Suunto app "export as JSON" (or a saved cloud sml export). Like
  /// [navTrack] it is a hand-off: the Suunto importer reads it into a dive
  /// the way the Suunto Cloud import does (so its DiveRoute arrives too,
  /// issue #1445), not the universal parser registry.
  suuntoJson,
  unknown;

  String get displayName => switch (this) {
    csv => 'CSV',
    submersionDivesCsv => 'Submersion Dives CSV',
    submersionSitesCsv => 'Submersion Sites CSV',
    submersionEquipmentCsv => 'Submersion Equipment CSV',
    submersionFillsCsv => 'Submersion Fills CSV',
    uddf => 'UDDF',
    macdiveXml => 'MacDive XML',
    macdiveSqlite => 'MacDive SQLite',
    subsurfaceXml => 'Subsurface XML',
    divingLogXml => 'Diving Log XML',
    divingLogSqlite => 'Diving Log',
    diveMateDdb => 'DiveMate',
    suuntoSml => 'Suunto SML',
    suuntoDm5 => 'Suunto DM5',
    fit => 'Garmin FIT',
    shearwaterDb => 'Shearwater Cloud',
    scubapro => 'Scubapro',
    danDl7 => 'DAN DL7',
    ratioXml => 'Ratio XML',
    sqlite => 'SQLite Database',
    navTrack => 'Navigation console log',
    suuntoJson => 'Suunto JSON',
    unknown => 'Unknown',
  };

  /// Whether the wizard asks the diver to map this format's columns.
  /// A self-describing format has no Map Fields step to send them back to,
  /// so a message about the file's columns cannot point at one (#2152).
  bool get mapsColumns => this == csv;

  /// Recognised, but imported by a dedicated flow rather than the universal
  /// pipeline: the wizard keeps the file on the file-selection step and
  /// shows that flow's hand-off card, a batch lists it as needing
  /// individual import, and a shared or dropped file opens the flow
  /// directly.
  bool get isHandoff => this == navTrack || this == suuntoJson;

  /// Whether this format has a parser implemented in v1.5.
  bool get isSupported => switch (this) {
    csv ||
    submersionDivesCsv ||
    submersionSitesCsv ||
    submersionEquipmentCsv ||
    submersionFillsCsv ||
    uddf ||
    subsurfaceXml ||
    fit ||
    shearwaterDb ||
    macdiveXml ||
    macdiveSqlite ||
    divingLogSqlite ||
    diveMateDdb ||
    danDl7 ||
    ratioXml => true,
    _ => false,
  };
}

/// Source applications that export dive data.
enum SourceApp {
  submersion,
  subsurface,
  macdive,
  divingLog,
  diveMate,
  shearwater,
  suunto,
  garminConnect,
  scubapro,
  ssiMyDiveGuide,
  dan,
  diverLog,
  ratio,
  generic;

  String get displayName => switch (this) {
    submersion => 'Submersion',
    subsurface => 'Subsurface',
    macdive => 'MacDive',
    divingLog => 'Diving Log',
    diveMate => 'DiveMate',
    shearwater => 'Shearwater',
    suunto => 'Suunto',
    garminConnect => 'Garmin Connect',
    scubapro => 'Scubapro',
    ssiMyDiveGuide => 'SSI MyDiveGuide',
    dan => 'DAN',
    diverLog => 'DiverLog+',
    ratio => 'Ratio Computers',
    generic => 'Unknown App',
  };

  /// Instructions for exporting from this app in a supported format.
  String? get exportInstructions => switch (this) {
    shearwater => null, // Native .db import supported
    ratio => null, // Native XML import supported
    suunto =>
      'In Suunto DM5, select your dives and go to File > Export > UDDF.',
    scubapro =>
      'In Scubapro LogTRAK, select your dives and export as UDDF format.',
    ssiMyDiveGuide =>
      'In the SSI app, go to My Logbook and export your dives as CSV.',
    divingLog =>
      'In Diving Log or DiveLogDT, export your logbook (the SQLite file, '
          'not DL7) and import it here. The DL7 export carries only depth '
          'and time, so sites, buddies, equipment, weights and trips are '
          'not in it.',
    dan =>
      'Export your dives as DAN DL7 (.zxu) files and import them directly '
          'into Submersion.',
    diverLog =>
      'In DiverLog+, sync your dives to DiveCloud. Then sign in at '
          'divecloud.net in a browser, select your dives, and choose Export '
          'to download a ZIP of DL7 (.zxu) files with photos. Import that '
          'ZIP directly into Submersion. Desktop DiverLog Full can also '
          'export .zxu files via Export Dive Data.',
    _ => null,
  };
}

/// A valid (source app, format) combination for the source override dropdown.
///
/// Each entry represents a specific import pathway that the system supports,
/// pairing an application with the file format it produces.
class SourceOverrideOption {
  final SourceApp sourceApp;
  final ImportFormat format;
  final String displayName;

  const SourceOverrideOption({
    required this.sourceApp,
    required this.format,
    required this.displayName,
  });

  /// All supported (app, format) combinations for the override dropdown.
  static const List<SourceOverrideOption> supported = [
    SourceOverrideOption(
      sourceApp: SourceApp.submersion,
      format: ImportFormat.csv,
      displayName: 'Submersion (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.submersion,
      format: ImportFormat.uddf,
      displayName: 'Submersion (UDDF)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.submersion,
      format: ImportFormat.submersionDivesCsv,
      displayName: 'Submersion (Dives CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.submersion,
      format: ImportFormat.submersionSitesCsv,
      displayName: 'Submersion (Sites CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.submersion,
      format: ImportFormat.submersionEquipmentCsv,
      displayName: 'Submersion (Equipment CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.submersion,
      format: ImportFormat.submersionFillsCsv,
      displayName: 'Submersion (Fills CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.subsurface,
      format: ImportFormat.csv,
      displayName: 'Subsurface (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.subsurface,
      format: ImportFormat.subsurfaceXml,
      displayName: 'Subsurface (XML)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.macdive,
      format: ImportFormat.csv,
      displayName: 'MacDive (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.macdive,
      format: ImportFormat.macdiveXml,
      displayName: 'MacDive (XML)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.macdive,
      format: ImportFormat.macdiveSqlite,
      displayName: 'MacDive (SQLite)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.divingLog,
      format: ImportFormat.csv,
      displayName: 'Diving Log (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.divingLog,
      format: ImportFormat.divingLogSqlite,
      displayName: 'Diving Log (Logbook)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.diveMate,
      format: ImportFormat.csv,
      displayName: 'DiveMate (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.diveMate,
      format: ImportFormat.diveMateDdb,
      displayName: 'DiveMate (database)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.shearwater,
      format: ImportFormat.csv,
      displayName: 'Shearwater (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.shearwater,
      format: ImportFormat.shearwaterDb,
      displayName: 'Shearwater (Cloud DB)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.garminConnect,
      format: ImportFormat.csv,
      displayName: 'Garmin Connect (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.garminConnect,
      format: ImportFormat.fit,
      displayName: 'Garmin Connect (FIT)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.suunto,
      format: ImportFormat.uddf,
      displayName: 'Suunto (UDDF)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.ssiMyDiveGuide,
      format: ImportFormat.csv,
      displayName: 'SSI MyDiveGuide (CSV)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.scubapro,
      format: ImportFormat.uddf,
      displayName: 'Scubapro (UDDF)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.diverLog,
      format: ImportFormat.danDl7,
      displayName: 'DiverLog+ (DL7)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.dan,
      format: ImportFormat.danDl7,
      displayName: 'DAN (DL7)',
    ),
    SourceOverrideOption(
      sourceApp: SourceApp.ratio,
      format: ImportFormat.ratioXml,
      displayName: 'Ratio Computers (XML)',
    ),
  ];

  /// Find the matching option for a given app and format pair, or null.
  ///
  /// When [format] is null (e.g. state from the old SourceApp-only override),
  /// returns the first option matching [sourceApp] so the UI still shows a
  /// selection.
  static SourceOverrideOption? findMatch(
    SourceApp? sourceApp,
    ImportFormat? format,
  ) {
    if (sourceApp == null) return null;
    for (final option in supported) {
      if (option.sourceApp == sourceApp && option.format == format) {
        return option;
      }
    }
    // Fallback: match by sourceApp only when format is unknown.
    if (format == null) {
      for (final option in supported) {
        if (option.sourceApp == sourceApp) return option;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SourceOverrideOption &&
          other.sourceApp == sourceApp &&
          other.format == format;

  @override
  int get hashCode => Object.hash(sourceApp, format);
}

/// Entity types that can be included in an import payload.
///
/// Mirrors the existing `UddfEntityType` but used across all import formats.
enum ImportEntityType {
  dives,
  sites,
  trips,
  equipment,
  equipmentSets,
  buddies,
  diveCenters,
  certifications,
  courses,
  tags,
  diveTypes,
  serviceRecords,
  media,

  /// Cylinder fills from the fills CSV (cylinder passports phase 5). Keyed
  /// by passport id, never by an imported item.
  fills;

  String get displayName => switch (this) {
    dives => 'Dives',
    sites => 'Sites',
    trips => 'Trips',
    equipment => 'Equipment',
    equipmentSets => 'Equipment Sets',
    buddies => 'Buddies',
    diveCenters => 'Dive Centers',
    certifications => 'Certifications',
    courses => 'Courses',
    tags => 'Tags',
    diveTypes => 'Dive Types',
    serviceRecords => 'Service Records',
    media => 'Photos',
    fills => 'Fills',
  };

  String get shortName => switch (this) {
    dives => 'Dives',
    sites => 'Sites',
    trips => 'Trips',
    equipment => 'Equipment',
    equipmentSets => 'Sets',
    buddies => 'Buddies',
    diveCenters => 'Centers',
    certifications => 'Certs',
    courses => 'Courses',
    tags => 'Tags',
    diveTypes => 'Types',
    serviceRecords => 'Service',
    media => 'Photos',
    fills => 'Fills',
  };
}
