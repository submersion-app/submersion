import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:submersion/core/utils/zip_listing.dart';

/// The name of the manifest inside a bundle.
const String kSeacraftEncManifestName = 'submersion-enc.json';

/// The manifest format this version writes.
const int kSeacraftEncBundleFormat = 1;

const int _maxDatBytes = 1024 * 1024;
const int _maxOtherBytes = 64 * 1024;

final _memberName = RegExp(r'^(\d{3})\.(DAT|LOC|T)$', caseSensitive: false);

/// Thrown when bytes are not a usable bundle.
class SeacraftEncBundleException implements Exception {
  final String message;

  const SeacraftEncBundleException(this.message);

  @override
  String toString() => 'SeacraftEncBundleException: $message';
}

/// The console's files of one recording, kept byte for byte, plus what the
/// app decided when it read them (design spec
/// 2026-12-09-seacraft-enc-ble-import-design.md, D2).
class SeacraftEncBundle {
  /// The three-digit route number, as in `013.DAT`.
  final String routeNumber;

  final Uint8List dat;
  final Uint8List? loc;
  final Uint8List? settings;

  /// Minutes added to the files' real UTC to get the dive's wall clock; null
  /// when the bundle came without a manifest and the offset is still to be
  /// resolved.
  final int? utcOffsetMinutes;

  const SeacraftEncBundle({
    required this.routeNumber,
    required this.dat,
    this.loc,
    this.settings,
    this.utcOffsetMinutes,
  });

  SeacraftEncBundle copyWith({int? utcOffsetMinutes}) => SeacraftEncBundle(
    routeNumber: routeNumber,
    dat: dat,
    loc: loc,
    settings: settings,
    utcOffsetMinutes: utcOffsetMinutes ?? this.utcOffsetMinutes,
  );

  /// The bundle as a ZIP: the files under the console's names, unchanged,
  /// and the manifest.
  Uint8List encode() {
    final archive = Archive()..add(ArchiveFile.bytes('$routeNumber.DAT', dat));
    if (loc != null) archive.add(ArchiveFile.bytes('$routeNumber.LOC', loc!));
    if (settings != null) {
      archive.add(ArchiveFile.bytes('$routeNumber.T', settings!));
    }
    final manifest = <String, Object?>{
      'format': kSeacraftEncBundleFormat,
      'route': routeNumber,
      if (utcOffsetMinutes != null) 'utcOffsetMinutes': utcOffsetMinutes,
    };
    archive.add(
      ArchiveFile.bytes(
        kSeacraftEncManifestName,
        utf8.encode(jsonEncode(manifest)),
      ),
    );
    return ZipEncoder().encodeBytes(archive);
  }
}

/// True when [bytes] start with a ZIP local file header.
bool isSeacraftEncBundleBytes(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4B &&
    bytes[2] == 0x03 &&
    bytes[3] == 0x04;

/// True when [fileNames], an archive's files, are one route's and nothing
/// else: one `NNN.DAT`, and at most its `NNN.LOC`, its `NNN.T`, the
/// manifest and the official app's CSV export of it (`... NNN.DAT.csv`), in
/// any folder. macOS's `__MACOSX` copies and hidden files do not count. For
/// callers that see every kind of ZIP: an archive of other files that
/// happens to hold a recording is someone else's, not a route.
bool isSeacraftEncBundleMembers(Iterable<String> fileNames) {
  final routes = <String>{};
  var recordings = 0;
  for (final name in fileNames) {
    // `.` and empty segments are no folder (`./013.DAT`, `/013.DAT`).
    final segments = [
      for (final s in name.split(RegExp(r'[/\\]')))
        if (s.isNotEmpty && s != '.') s,
    ];
    if (segments.isEmpty) continue;
    if (segments.any((s) => s.startsWith('.') || s == '__MACOSX')) continue;
    final base = segments.last;
    if (base == kSeacraftEncManifestName) continue;
    final member = _memberName.firstMatch(base);
    if (member != null) {
      routes.add(member.group(1)!);
      if (member.group(2)!.toUpperCase() == 'DAT') recordings++;
      continue;
    }
    final export = _csvExportName.firstMatch(base);
    if (export == null) return false;
    routes.add(export.group(1)!);
  }
  return recordings == 1 && routes.length == 1;
}

/// The official app's CSV export of a recording, `Route <date> NNN.DAT.csv`.
final _csvExportName = RegExp(
  r'(?:^|\D)(\d{3})\.dat\.csv$',
  caseSensitive: false,
);

/// [isSeacraftEncBundleMembers] for a ZIP in memory; false for anything that
/// is not a readable ZIP.
bool isSeacraftEncBundleOnly(Uint8List bytes) {
  if (!isSeacraftEncBundleBytes(bytes)) return false;
  try {
    return isSeacraftEncBundleMembers([
      for (final member in seacraftEncZipMembers(InputMemoryStream(bytes)))
        member.name,
    ]);
  } catch (_) {
    return false;
  }
}

/// The files of the ZIP in [input], from its central directory alone
/// ([listZipMembers]); folders are left out. Nothing is inflated here, so
/// any ZIP, a crafted one included, is listed in the memory its directory
/// takes: each member is inflated later by its reader, under that reader's
/// cap.
List<ArchiveFile> seacraftEncZipMembers(InputStream input) => [
  for (final member in listZipMembers(input))
    if (member.isFile) member,
];

/// The route number of the one recording in bundle [bytes] (`013` for a
/// ZIP holding `013.DAT`, in any folder), read from the ZIP's directory
/// alone, so nothing is inflated. Null when [bytes] are not a readable ZIP
/// holding exactly one recording.
///
/// Route matching reads it for a route whose name carries no route number,
/// such as a bundle kept under the name it was picked under (design spec
/// 2026-12-19-seacraft-enc-plan-and-source-names-design.md, D15).
String? seacraftEncBundleRouteNumber(Uint8List bytes) {
  final List<ArchiveFile> members;
  try {
    members = seacraftEncZipMembers(InputMemoryStream(bytes));
  } catch (_) {
    // Not a readable ZIP: no route to name.
    return null;
  }
  final numbers = {
    for (final member in members)
      if (_memberName.firstMatch(member.name.split(RegExp(r'[/\\]')).last)
          case final match? when match.group(2)!.toUpperCase() == 'DAT')
        match.group(1)!,
  };
  return numbers.length == 1 ? numbers.single : null;
}

/// Reads a bundle: one written by [SeacraftEncBundle.encode], or a ZIP of the
/// console's files put together by hand.
///
/// Only the expected names are read (`NNN.DAT`, `NNN.LOC`, `NNN.T`, the
/// manifest), each checked against its cap before it is inflated; anything
/// else is ignored (D15). Folders inside the archive are ignored too, so a ZIP
/// of a folder works. Throws [SeacraftEncBundleException] for a damaged
/// archive or member (each is checked against its checksum), one without
/// exactly one `.DAT`, or a member over its cap.
SeacraftEncBundle readSeacraftEncBundle(Uint8List bytes) {
  final List<ArchiveFile> archive;
  try {
    archive = seacraftEncZipMembers(InputMemoryStream(bytes));
  } catch (e) {
    throw SeacraftEncBundleException('not a readable ZIP: $e');
  }

  final files = <String, Map<String, ArchiveFile>>{};
  ArchiveFile? manifestEntry;
  for (final entry in archive) {
    final base = entry.name.split(RegExp(r'[/\\]')).last;
    if (base == kSeacraftEncManifestName) {
      manifestEntry = entry;
      continue;
    }
    final match = _memberName.firstMatch(base);
    if (match == null) continue;
    (files[match.group(1)!] ??= {})[match.group(2)!.toUpperCase()] = entry;
  }

  final withDat = files.entries.where((e) => e.value.containsKey('DAT'));
  if (withDat.length != 1) {
    throw SeacraftEncBundleException(
      withDat.isEmpty
          ? 'no NNN.DAT in the archive'
          : 'more than one recording in the archive',
    );
  }
  final route = withDat.single.key;
  final members = withDat.single.value;

  final manifest = manifestEntry == null
      ? null
      : _readManifest(_inflate(manifestEntry, _maxOtherBytes));
  // Trusted only within the real zones, UTC-12 to UTC+14, as the import's
  // own offset resolution is: anything else is a corrupt or edited manifest,
  // and the offset is resolved again.
  final offset = manifest?['utcOffsetMinutes'];

  return SeacraftEncBundle(
    routeNumber: route,
    dat: _inflate(members['DAT']!, _maxDatBytes),
    loc: members['LOC'] == null
        ? null
        : _inflate(members['LOC']!, _maxOtherBytes),
    settings: members['T'] == null
        ? null
        : _inflate(members['T']!, _maxOtherBytes),
    utcOffsetMinutes: offset is int && offset >= -720 && offset <= 840
        ? offset
        : null,
  );
}

Uint8List _inflate(ArchiveFile entry, int cap) {
  if (entry.size > cap) {
    throw SeacraftEncBundleException('${entry.name} is larger than $cap bytes');
  }
  // The declared size may lie: inflate into an output that stops at the
  // cap, so a member that claims little and inflates to a lot fails there
  // instead of filling memory first.
  final output = _CappedOutput(cap, entry.name);
  try {
    entry.writeContent(output);
  } on SeacraftEncBundleException {
    rethrow;
  } catch (e) {
    throw SeacraftEncBundleException('${entry.name} cannot be read: $e');
  }
  final bytes = Uint8List.fromList(output.getBytes());
  // The decoder checks no checksum, and a stored member damaged in transit
  // inflates without complaint.
  if (entry.crc32 != null && getCrc32(bytes) != entry.crc32) {
    throw SeacraftEncBundleException('${entry.name} is damaged');
  }
  return bytes;
}

/// An inflate target that refuses to grow past [cap] bytes.
class _CappedOutput extends OutputMemoryStream {
  _CappedOutput(this.cap, this.name);

  final int cap;
  final String name;

  void _check(int more) {
    if (length + more > cap) {
      throw SeacraftEncBundleException('$name is larger than $cap bytes');
    }
  }

  @override
  void writeByte(int value) {
    _check(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _check(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _check(stream.length);
    super.writeStream(stream);
  }
}

Map<String, Object?>? _readManifest(Uint8List bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}
