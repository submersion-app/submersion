import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../sqlite_logbooks/macdive_logbook.dart';

/// Creates a minimal MacDive-shaped SQLite database at [path] and returns
/// the [File]. Populates:
///
/// - 3 dives (dive-uuid-1, dive-uuid-2, dive-uuid-3)
/// - 2 sites: "Test Reef" (salt, Mexico) and "Freshwater Springs" (fresh, USA)
/// - 2 buddies: Alice, Bob
/// - 2 tags: Reef, Photography
/// - 1 gear item: Hydros Pro (Scubapro BCD)
/// - 2 gas mixes: EAN32, EAN80
/// - 2 tanks: AL80, Steel 72
/// - 3 tank-and-gas rows (dive 1: AL80+EAN32; dive 2: AL80+EAN32;
///   dive 3: Steel 72 + EAN80)
/// - Junctions: dive 1 ↔ Alice,Bob; dive 2 ↔ Bob; dive 3 ↔ (no buddies).
///   Dive 1 ↔ Reef+Photography; Dive 2 ↔ Reef. Dive 1 ↔ gear-uuid-1.
/// - `ZMETADATA.ZIDENTIFIER = 'SystemOfUnits'` → `ZALL = 'Metric'`.
///
/// BLOB columns (`ZRAWDATA`, `ZSAMPLES`, `ZTIMEZONE`) are left NULL —
/// tests for bplist decoding use the real-sample fixtures committed in
/// `bplist_samples/`.
///
/// If a file already exists at [path] it is deleted first. Schema
/// mirrors the subset of MacDive's real schema that tasks 8-10 actually
/// query — it is NOT complete (e.g. full Core Data Z_METADATA /
/// Z_PRIMARYKEY / Z_MODELCACHE tables are omitted since the reader
/// doesn't query them).
///
/// [includeDiveImages] controls whether the `ZDIVEIMAGE` table exists at
/// all: older MacDive libraries and some exports omit it, and the reader
/// must treat that as "no photos" rather than as a broken file.
///
/// [includeDivers] adds two MacDive divers (issue #1893): Ann Lee owns dives
/// 1 and 2, Bo Ray owns the certification, and dive 3 names no diver.
File buildSyntheticMacDiveDb(
  String path, {
  bool includeDiveImages = true,
  bool includeDivers = false,
}) {
  final f = File(path);
  if (f.existsSync()) f.deleteSync();
  final db = sqlite3.open(path);
  try {
    fillMacDiveLogbook(
      db,
      includeDiveImages: includeDiveImages,
      includeDivers: includeDivers,
    );
  } finally {
    db.close();
  }
  return f;
}
