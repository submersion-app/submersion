import 'dart:typed_data';

import 'package:submersion/features/nav_track/data/services/parsers/parsed_nav_track.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_csv_parser.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_dat_parser.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_loc_parser.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/domain/nav_track_origin.dart';
import 'package:submersion/features/nav_track/domain/seacraft_enc_anchor.dart';

/// [bytes] as a bundle, with an unreadable archive reported the way every
/// other unreadable route file is.
SeacraftEncBundle readSeacraftEncBundleForImport(Uint8List bytes) {
  try {
    return readSeacraftEncBundle(bytes);
  } on SeacraftEncBundleException catch (e) {
    throw NavTrackParseException(e.message);
  }
}

final _consoleDatName = RegExp(r'(?:^|\D)\d{3}\.dat$', caseSensitive: false);

/// True when [fileName] is the console's name for a recording, `NNN.DAT`
/// (with any prefix a copy or a download adds). Its records carry no
/// signature, so the name is what tells it from another app's `.dat`.
bool isSeacraftEncConsoleDatName(String fileName) =>
    _consoleDatName.hasMatch(fileName);

/// True when [bytes] picked or received as [fileName] are the console's own
/// files rather than its CSV: a ZIP of one recording's files and nothing
/// else (as "Export original files" writes), or a `NNN.DAT` of whole
/// records. Strict on purpose, for callers that see every kind of file: any
/// other ZIP is someone else's archive, even one that holds a recording, and
/// other apps write `.dat` files too.
bool isSeacraftEncConsoleFile(String fileName, Uint8List bytes) {
  if (isSeacraftEncBundleBytes(bytes)) {
    if (!isSeacraftEncBundleOnly(bytes)) return false;
    try {
      readSeacraftEncBundle(bytes);
      return true;
    } on SeacraftEncBundleException {
      return false;
    }
  }
  return isSeacraftEncConsoleDatName(fileName) &&
      bytes.length >= 2 * kSeacraftEncDatRecordBytes &&
      bytes.length % kSeacraftEncDatRecordBytes == 0;
}

/// A route's stored original file read again: a bundle written by this app,
/// or a Seacraft ENC CSV. Throws [NavTrackParseException] for anything else,
/// including a bundle without its time zone offset (every stored bundle has
/// one).
ParsedNavTrack parseStoredSeacraftEncFile(Uint8List file) {
  if (!isSeacraftEncBundleBytes(file)) return parseSeacraftEncCsv(file);
  final bundle = readSeacraftEncBundleForImport(file);
  if (bundle.utcOffsetMinutes == null) {
    throw const NavTrackParseException('bundle has no time zone offset');
  }
  return readSeacraftEncRoute(bundle);
}

/// The first and last record time of [dat], real UTC, for resolving the
/// time zone before the route is read. Throws [NavTrackParseException] for a
/// file that is not a whole number of records or has fewer than two.
({DateTime first, DateTime last}) seacraftEncUtcSpan(Uint8List dat) {
  final records = readSeacraftEncDat(dat);
  if (records.length < 2) {
    throw const NavTrackParseException(
      'file has fewer than two samples',
      reason: NavTrackParseReason.tooShort,
    );
  }
  DateTime at(int s) =>
      DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
  return (
    first: at(records.first.utcSeconds),
    last: at(records.last.utcSeconds),
  );
}

/// [bundle] as a route: its samples in the app's wall-clock time, rebased
/// on the dive's start, with the console's markers, its own anchor (design
/// spec 2026-12-09-seacraft-enc-ble-import-design.md, D4) and its settings
/// as source metadata (D5).
///
/// [bundle] must carry its time zone offset. Throws [NavTrackParseException]
/// when the `.DAT` is unusable; the `.LOC` and `.T` only add to a recording
/// that stands on its own and never fail it.
ParsedNavTrack readSeacraftEncRoute(SeacraftEncBundle bundle) {
  final offset = bundle.utcOffsetMinutes;
  if (offset == null) {
    throw ArgumentError.value(bundle, 'bundle', 'has no time zone offset');
  }
  final converted = navTrackPointsFromEnc(
    readSeacraftEncDat(bundle.dat),
    utcOffsetMinutes: offset,
  );

  final fixes = bundle.loc == null
      ? const <SeacraftEncGpsFix>[]
      : readSeacraftEncLoc(bundle.loc!);
  final settings = bundle.settings == null
      ? null
      : readSeacraftEncSettings(bundle.settings!);

  final anchor = seacraftEncAnchor(
    points: converted.points,
    fixes: [
      for (final fix in fixes)
        (timestamp: fix.utcSeconds + offset * 60, position: fix.position),
    ],
    planOrigin: settings?.planOrigin,
  );

  final values = settings?.values ?? const <String, String>{};
  return ParsedNavTrack(
    points: rebaseOnActiveStart(converted.points),
    markers: converted.markers,
    anchor: anchor?.position,
    sourceMetadata: values.isEmpty ? null : Map.unmodifiable(values),
  );
}
