import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../sqlite_logbooks/divemate_logbook.dart';

/// A synthetic DiveMate `.ddb` logbook (#3110), returned as file bytes.
///
/// The tables and columns are DiveMate 5.0's, taken from a real export; the
/// rows are invented, so no diver's data is committed. DiveMate writes Diving
/// Log 5's schema and has drifted from it, which is what these rows exercise:
///
/// - Dive 11 (#42): Attersee, everything filled in. Fresh water, rating 4,
///   German visibility, current, waves and weather text, shore entry, a boat,
///   a surface interval, two sidemount cylinders (aluminium F1, steel F2)
///   with transmitter pressures in `Profile3`, linked buddy Sam beside the
///   free-text name Toni, and an equipment set in `UsedEquip`.
/// - Dive 12 (#43): `Status` 2, discarded in DiveMate.
/// - Dive 13 (#44): no site (`PlaceID` 0), boat entry, visibility in metres,
///   an unknown surface interval (`0:0-1`), a bottom cylinder plus a deco
///   cylinder.
/// - Dive 14 (#300): the same dive as 13 imported twice in DiveMate, with a
///   different number, a slightly different profile and a linked buddy.
///
/// [withDbInfo] false drops the `DBInfo` table, and [withTypeOfDive] false
/// drops the `TypeOfDive` column, so detection's fallbacks can be tested.
Uint8List buildDiveMateDdb({
  bool withDbInfo = true,
  bool withTypeOfDive = true,
}) {
  final dir = Directory.systemTemp.createTempSync('divemate_ddb');
  try {
    final path = p.join(dir.path, 'DiveMate.ddb');
    final db = sqlite3.open(path);
    try {
      fillDiveMateLogbook(
        db,
        withDbInfo: withDbInfo,
        withTypeOfDive: withTypeOfDive,
      );
    } finally {
      db.close();
    }
    return File(path).readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}
