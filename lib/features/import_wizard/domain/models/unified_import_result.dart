import 'package:submersion/features/dive_computer/data/services/planned_dive_fill_service.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_file_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/import_notice.dart';

/// The outcome of a completed unified import wizard run.
///
/// Holds per-entity-type import counts, the number of dives consolidated
/// with existing log entries, the number of dives whose source data was
/// replaced, skipped items, and an optional error message.
class UnifiedImportResult {
  /// Number of entities imported, keyed by [ImportEntityType].
  final Map<ImportEntityType, int> importedCounts;

  /// Number of dives that were consolidated with an existing dive log entry.
  final int consolidatedCount;

  /// Number of dives whose source data was replaced with freshly downloaded
  /// data (replaceSource duplicate action).
  final int updatedCount;

  /// Dives already in the log whose times this import corrected: Apple Watch
  /// dives saved as the real instant before #2811 (issue #2812).
  final int timesCorrectedCount;

  /// The dives [timesCorrectedCount] counts. Weather fetched for the time they
  /// had before is that of another hour, so the wizard asks about it (issue
  /// #6272).
  final Set<String> timesCorrectedDiveIds;

  /// Planned dives filled from a download and promoted (issue #2002).
  final int filledCount;

  /// One outcome per filled planned dive, so the summary can undo them.
  final List<PlannedDiveFillOutcome> fillOutcomes;

  /// Number of items that were skipped (e.g. detected duplicates the user
  /// chose not to import).
  final int skippedCount;

  /// IDs of the dives that were imported, for post-import filtering.
  final List<String> importedDiveIds;

  /// The newest dive of a dive computer download, by when it ended, when
  /// this import wrote it as new. Null when that dive was merged into a
  /// logged one or left out, when a download that sends its oldest dives
  /// first was cut off before it, when a downloaded dive came without its
  /// time, and for every other source. The phone's position during the
  /// download stands for this dive only (issue #5967).
  final String? newestDownloadedDiveId;

  /// The dives a download wrote as new whose computer sent no time: each is
  /// filed at the moment of the download, which says nothing about when it
  /// was made. Nothing that depends on the date, such as the weather, may be
  /// looked up for them (issue #6272).
  final Set<String> undatedDiveIds;

  /// Whether the dives were read from the dive computer itself: a download,
  /// or a Garmin watch connected by cable. Only then are they linked to the
  /// nearest own site without asking; files are imported at a desk, away from
  /// the site, and keep the review (issue #5967).
  final bool fromDeviceDownload;

  /// Dives already in the log that this import wrote into: a download
  /// consolidated onto them, replaced their source, or corrected their times.
  /// Only the GPS track sweep reads these (issue #3704); "View Dives", rules
  /// and site matching keep to [importedDiveIds], and tags read
  /// [mergedOrReplacedDiveIds].
  final List<String> updatedExistingDiveIds;

  /// Dives already in the log that now hold this import's data: a download
  /// was merged into them, or replaced their source. The import's tags go on
  /// these as well as on [importedDiveIds] (issue #5731). Unlike
  /// [updatedExistingDiveIds] it holds no dive whose times were only
  /// corrected, since the import added nothing to those.
  final List<String> mergedOrReplacedDiveIds;

  /// IDs of the sites the import created (universal imports only; other
  /// sources create none), for the logbook rules pass (#3513).
  final List<String> importedSiteIds;

  /// Non-null when the import failed with an error.
  final String? errorMessage;

  /// Per-file outcomes for bulk imports; empty for single-file/DC imports.
  final List<ImportFileOutcome> fileOutcomes;

  /// Number of photos attached to imported dives (ZIP imports only).
  final int attachedPhotoCount;

  /// Photos in an imported archive that matched no dive file — surfaced in
  /// the summary so photos are never silently dropped.
  final int unmatchedPhotoCount;

  /// Data the source files did not contain, grouped by kind. The import still
  /// succeeded; these explain why an expected figure is blank.
  final List<ImportNotice> notices;

  /// What each profile received when one import wrote to several
  /// (issue #1893). Empty for an import into the active profile alone.
  final List<DiverImportOutcome> diverOutcomes;

  const UnifiedImportResult({
    required this.importedCounts,
    required this.consolidatedCount,
    this.updatedCount = 0,
    this.timesCorrectedCount = 0,
    this.timesCorrectedDiveIds = const {},
    this.filledCount = 0,
    this.fillOutcomes = const [],
    required this.skippedCount,
    this.importedDiveIds = const [],
    this.newestDownloadedDiveId,
    this.undatedDiveIds = const {},
    this.fromDeviceDownload = false,
    this.updatedExistingDiveIds = const [],
    this.mergedOrReplacedDiveIds = const [],
    this.importedSiteIds = const [],
    this.errorMessage,
    this.fileOutcomes = const [],
    this.attachedPhotoCount = 0,
    this.unmatchedPhotoCount = 0,
    this.notices = const [],
    this.diverOutcomes = const [],
  });
}
