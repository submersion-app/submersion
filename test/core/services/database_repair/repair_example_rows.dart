import 'package:submersion/core/database/database.dart';

/// Where dive `moved` starts before it is repaired.
const kStartOfMovedDive = 1767261000000;

/// The entry of dive `moved`, seven and a half minutes after its start.
const kEntryOfMovedDive = 1767261450000;

const combinedOtu = "SELECT otu FROM dives WHERE id = 'combined'";
const startOfMovedDive = "SELECT dive_date_time FROM dives WHERE id = 'moved'";
const durationOfSource =
    "SELECT duration FROM dive_data_sources WHERE id = 's-short'";
const lastServiceDate =
    "SELECT last_service_date FROM equipment WHERE id = 'reg'";
const duplicateIsShown =
    "SELECT is_primary FROM dive_profile_series WHERE id = 'other'";
const nameOfLabelledTank =
    "SELECT tank_name FROM dive_tanks WHERE id = 'labelled'";

String _dive(String id, String columns, String values) =>
    'INSERT INTO dives (id, dive_date_time, created_at, updated_at, $columns) '
    "VALUES ('$id', $kStartOfMovedDive, 1, 1, $values)";

String _source(String id, String diveId, String columns, String values) =>
    'INSERT INTO dive_data_sources (id, dive_id, imported_at, created_at, '
    "$columns) VALUES ('$id', '$diveId', 1, 1, $values)";

/// A filled plan still starting at the plan's time.
Future<void> insertDiveWithWrongStart(AppDatabase db) =>
    db.customStatement(_dive('moved', 'entry_time', '$kEntryOfMovedDive'));

/// One row each in four old shapes that older builds left: a combined dive
/// with its first segment's OTU, a filled plan starting at the plan's time, a
/// source holding its bottom time as its duration, and an item whose last
/// service is older than its newest record.
Future<void> insertWrongDiveDetails(AppDatabase db) async {
  for (final sql in [
    _dive('combined', 'otu', '10'),
    _source(
      's-a',
      'combined',
      'is_primary, merge_source_slot, entry_time, exit_time, otu',
      '0, 0, 1000, 2000, 10',
    ),
    _source(
      's-b',
      'combined',
      'is_primary, merge_source_slot, entry_time, exit_time, otu',
      '0, 1, 3000, 4000, 20',
    ),
    _dive('moved', 'entry_time', '$kEntryOfMovedDive'),
    _dive('short', 'runtime', '3600'),
    _source(
      's-short',
      'short',
      'is_primary, duration, entry_time, exit_time',
      '1, 1500, 1000, 4600',
    ),
    "INSERT OR IGNORE INTO divers (id, name, created_at, updated_at) "
        "VALUES ('me', 'Me', 1, 1)",
    'INSERT INTO equipment (id, diver_id, name, type, last_service_date, '
        "created_at, updated_at) VALUES ('reg', 'me', 'Reg', 'regulator', "
        '1000, 1, 1)',
    'INSERT INTO service_records (id, equipment_id, service_category, '
        "service_date, created_at, updated_at) VALUES ('sr', 'reg', "
        "'annual', 2000, 1, 1)",
  ]) {
    await db.customStatement(sql);
  }
}

/// A dive's profile that never got its history row.
Future<void> insertProfileWithoutHistory(AppDatabase db) async {
  for (final sql in [
    'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d', 1, 1, 1)",
    'INSERT INTO dive_profile_series (id, dive_id, is_primary, sample_count, '
        'start_timestamp, end_timestamp, max_depth, first_depth, last_depth, '
        'codec_version, samples, created_at, updated_at) '
        "VALUES ('p', 'd', 0, 0, 0, 0, 0, 0, 0, 1, x'00', 1, 1)",
  ]) {
    await db.customStatement(sql);
  }
}

/// A download of [own] with its profile, and the same minutes again under
/// [other], a computer the dive has no data source of.
Future<void> insertDuplicateProfile(
  AppDatabase db, {
  required String own,
  required String other,
}) async {
  String series(String id, String computer) =>
      'INSERT INTO dive_profile_series (id, dive_id, computer_id, source_id, '
      'is_primary, sample_count, start_timestamp, end_timestamp, max_depth, '
      'first_depth, last_depth, codec_version, samples, created_at, '
      "updated_at) VALUES ('$id', 'twice', '$computer', 's-twice', 1, 2, 0, "
      "600, 10, 0, 0, 1, x'00', 1, 1)";
  for (final sql in [
    _dive('twice', 'computer_id', "'$own'"),
    _source('s-twice', 'twice', 'is_primary, computer_id', "1, '$own'"),
    series('own', own),
    series('other', other),
  ]) {
    await db.customStatement(sql);
  }
}

/// A cylinder named as the transmitter that feeds it is labelled: either an
/// older build filed the label there, or the diver chose the name.
Future<void> insertLabelNamedTank(AppDatabase db) async {
  for (final sql in [
    "INSERT OR IGNORE INTO divers (id, name, created_at, updated_at) "
        "VALUES ('me', 'Me', 1, 1)",
    'INSERT INTO transmitters (id, diver_id, transmitter_serial, label, '
        "tank_role, created_at, updated_at) VALUES ('tx', 'me', 'T1', 'Left', "
        "'backGas', 1, 1)",
    _dive('tank-dive', 'diver_id', "'me'"),
    'INSERT INTO dive_tanks (id, dive_id, tank_name, transmitter_serial) '
        "VALUES ('labelled', 'tank-dive', 'Left', 'T1')",
  ]) {
    await db.customStatement(sql);
  }
}
