import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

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

/// Reads a bundle: one written by [SeacraftEncBundle.encode], or a ZIP of the
/// console's files put together by hand.
///
/// Only the expected names are read (`NNN.DAT`, `NNN.LOC`, `NNN.T`, the
/// manifest), each checked against its cap before it is inflated; anything
/// else is ignored (D15). Folders inside the archive are ignored too, so a ZIP
/// of a folder works. Throws [SeacraftEncBundleException] for a damaged
/// archive, one without exactly one `.DAT`, or a member over its cap.
SeacraftEncBundle readSeacraftEncBundle(Uint8List bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (e) {
    throw SeacraftEncBundleException('not a readable ZIP: $e');
  }

  final files = <String, Map<String, ArchiveFile>>{};
  ArchiveFile? manifestEntry;
  for (final entry in archive) {
    if (!entry.isFile) continue;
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
  final Uint8List content;
  try {
    content = entry.readBytes() ?? Uint8List(0);
  } catch (e) {
    throw SeacraftEncBundleException('${entry.name} cannot be read: $e');
  }
  // The declared size may lie; the inflated length is what counts.
  if (content.length > cap) {
    throw SeacraftEncBundleException('${entry.name} is larger than $cap bytes');
  }
  return content;
}

Map<String, Object?>? _readManifest(Uint8List bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}
