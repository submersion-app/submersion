import 'package:drift/drift.dart';

/// Each photo's check for divers (issue #5887): which diver model looked
/// and when. Local-only by construction, like the crop embeddings: any
/// device with the model can look again, so it carries no HLC, is never
/// synced and is never backed up. A photo the diver model failed on has no
/// row, so it is looked at again.
@DataClassName('DiverCheckRow')
class DiverChecks extends Table {
  @override
  String get tableName => 'diver_checks';

  /// The photo in the main database.
  TextColumn get mediaId => text()();

  /// The `peopleDetector` block's id the check was made with. A check made
  /// with another id is made again.
  TextColumn get peopleDetectorId => text()();

  /// Milliseconds since the epoch, UTC.
  IntColumn get checkedAt => integer()();

  @override
  Set<Column> get primaryKey => {mediaId};
}

/// The divers a photo's check found: one row per box, best first by
/// [rank], normalised 0 to 1 against the full image.
@DataClassName('DiverMarkRow')
class DiverMarks extends Table {
  @override
  String get tableName => 'diver_marks';

  TextColumn get id => text()();
  TextColumn get mediaId => text()();

  /// 0 for the best-scoring box.
  IntColumn get rank => integer()();
  RealColumn get boxX => real()();
  RealColumn get boxY => real()();
  RealColumn get boxWidth => real()();
  RealColumn get boxHeight => real()();
  RealColumn get score => real()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The tables as [DiverChecks] and [DiverMarks] declare them, for the open
/// backstop that heals a database a colliding branch stamped at v29 first.
/// Keep the columns in step with the classes.
const String kCreateDiverChecksSql = '''
  CREATE TABLE IF NOT EXISTS diver_checks (
    media_id TEXT NOT NULL,
    people_detector_id TEXT NOT NULL,
    checked_at INTEGER NOT NULL,
    PRIMARY KEY (media_id)
  )
''';

const String kCreateDiverMarksSql = '''
  CREATE TABLE IF NOT EXISTS diver_marks (
    id TEXT NOT NULL,
    media_id TEXT NOT NULL,
    rank INTEGER NOT NULL,
    box_x REAL NOT NULL,
    box_y REAL NOT NULL,
    box_width REAL NOT NULL,
    box_height REAL NOT NULL,
    score REAL NOT NULL,
    PRIMARY KEY (id)
  )
''';

/// The marks are read and removed by photo; run on every open, so a fresh
/// database, an upgraded one and a colliding v29 all have it.
const String kCreateDiverMarksIndexSql =
    'CREATE INDEX IF NOT EXISTS idx_diver_marks_media '
    'ON diver_marks (media_id)';

/// Each video's check for divers (issue #5887): which diver model and
/// tracker looked, and the stretches they covered. Local-only, like
/// [DiverChecks]: never synced, never backed up.
@DataClassName('DiverVideoCheckRow')
class DiverVideoChecks extends Table {
  @override
  String get tableName => 'diver_video_checks';

  /// The video in the main database.
  TextColumn get mediaId => text()();

  /// The `peopleDetector` block's id the check was made with.
  TextColumn get peopleDetectorId => text()();

  /// The diver tracker's version the check was made with.
  IntColumn get trackerVersion => integer()();

  /// The video's length when it was checked, in milliseconds.
  IntColumn get durationMs => integer()();

  /// The stretches scanned for divers, in the fish run's encoding
  /// (`encodeScannedRanges`).
  BlobColumn get scannedRanges => blob()();

  /// Milliseconds since the epoch, UTC.
  IntColumn get checkedAt => integer()();

  @override
  Set<Column> get primaryKey => {mediaId};
}

/// The divers a video's check followed: one row per track, its path in
/// the fish tracks' encoding (`encodeTrackPath`).
@DataClassName('DiverTrackRow')
class DiverTracks extends Table {
  @override
  String get tableName => 'diver_tracks';

  TextColumn get id => text()();
  TextColumn get mediaId => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();

  /// The detector's best score along the track.
  RealColumn get score => real()();
  BlobColumn get trackPath => blob()();

  /// Ended where the tracker could not tell which diver went on: never
  /// taken up again by a later run. Added within v31 before it shipped;
  /// the open backstop adds it to a dev database stamped without it.
  BoolColumn get endedInDoubt => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// The v31 tables as [DiverVideoChecks] and [DiverTracks] declare them,
/// for the open backstop that heals a database a colliding branch stamped
/// at v31 first. Keep the columns in step with the classes.
const String kCreateDiverVideoChecksSql = '''
  CREATE TABLE IF NOT EXISTS diver_video_checks (
    media_id TEXT NOT NULL,
    people_detector_id TEXT NOT NULL,
    tracker_version INTEGER NOT NULL,
    duration_ms INTEGER NOT NULL,
    scanned_ranges BLOB NOT NULL,
    checked_at INTEGER NOT NULL,
    PRIMARY KEY (media_id)
  )
''';

const String kCreateDiverTracksSql = '''
  CREATE TABLE IF NOT EXISTS diver_tracks (
    id TEXT NOT NULL,
    media_id TEXT NOT NULL,
    start_ms INTEGER NOT NULL,
    end_ms INTEGER NOT NULL,
    score REAL NOT NULL,
    track_path BLOB NOT NULL,
    ended_in_doubt INTEGER NOT NULL DEFAULT 0
      CHECK (ended_in_doubt IN (0, 1)),
    PRIMARY KEY (id)
  )
''';

/// [DiverTracks.endedInDoubt] for a table made before it, by the open
/// backstop's column check.
const Map<String, String> kDiverTracksLaterColumns = {
  'ended_in_doubt':
      'INTEGER NOT NULL DEFAULT 0 CHECK (ended_in_doubt IN (0, 1))',
};

/// The tracks are read and removed by video; run on every open.
const String kCreateDiverTracksIndexSql =
    'CREATE INDEX IF NOT EXISTS idx_diver_tracks_media '
    'ON diver_tracks (media_id)';
