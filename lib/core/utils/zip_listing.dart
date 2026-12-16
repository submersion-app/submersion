import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// The members of the ZIP in [input], read from its central directory alone.
///
/// Nothing is inflated here, so any ZIP, a crafted one included, is listed in
/// the memory its directory takes: each member is inflated later by whoever
/// reads it, under that reader's own cap. Use this instead of `ZipDecoder` for
/// a ZIP that has not been checked yet. archive's `ZipDecoder` inflates any
/// member its directory marks as a Unix symbolic link as soon as it lists the
/// archive, with no size cap, to read the link's target (issue #5755). Here
/// such a member is listed as the plain file it holds.
///
/// Mirrors the decoder otherwise: a name ending in `/` or `\` is a folder,
/// the first member of a repeated name wins, and bytes with no ZIP structure
/// list as an empty archive. The decoder's `verify` flag is not mirrored: in
/// archive 4.0.9 it checks nothing. Throws what `ZipDirectory.read` throws
/// for an archive it cannot read (an encrypted one, for example).
Archive listZipMembers(InputStream input, {String? password}) {
  final directory = ZipDirectory()..read(input, password: password);
  final archive = Archive();
  for (final header in directory.fileHeaders) {
    final file = header.file;
    if (file == null) continue;
    final name = file.filename;
    if (archive.find(name) != null) continue;
    final isFolder = name.endsWith('/') || name.endsWith('\\');
    final entry = isFolder
        ? ArchiveFile.directory(name)
        : ArchiveFile.file(name, file.uncompressedSize, file);
    archive.add(
      entry
        ..compression = file.compressionMethod
        ..mode = header.externalFileAttributes >> 16
        ..crc32 = file.crc32
        ..lastModTime = file.lastModFileDate << 16 | file.lastModFileTime,
    );
  }
  return archive;
}

/// The size in bytes of the central directory [listZipMembers] would walk
/// in [zip], read from the end records alone; null when there is no
/// end-of-central-directory record within the last 64 KiB and 22 bytes
/// (the record and the longest comment it can carry), as for bytes with no
/// ZIP structure. The search stops there rather than scanning the whole
/// input, so a caller refuses such bytes without listing them.
///
/// `ZipDirectory.read` builds several objects for every entry, a 46-byte
/// minimum each, and walks the whole region the end record names, not the
/// entry count it declares. So a caller bounds what listing costs by
/// checking this first (issue #5759). Mirrors that read step for step: the
/// same backward search for the end record, in 1024-byte chunks, and the
/// ZIP64 record's size in place of the 32-bit one wherever a ZIP64 locator
/// sits right before the end record. Where it finds a record, it is the one
/// `ZipDirectory` finds. Throws [FormatException] where those records point
/// outside [zip].
int? zipCentralDirectorySize(Uint8List zip) => _centralDirectory(zip)?.size;

/// The bytes of local-header names and extra fields that [listZipMembers]
/// reads from [zip]: one local header per central directory entry, each
/// holding a name and an extra field of up to 64 KiB. Many entries can name
/// one local header, so this is not bounded by the directory's own size,
/// and a caller checks it beside [zipCentralDirectorySize] (issue #5759).
///
/// Walks the directory as `ZipDirectory.read` does and stops once the sum
/// passes [stopAbove]. Throws [FormatException] for bytes with no end
/// record, an entry whose local header lies outside [zip], or an entry
/// whose local header offset is in a ZIP64 extra field (0xFFFFFFFF), which
/// no archive under 4 GiB needs.
int zipLocalHeaderBytes(Uint8List zip, {required int stopAbove}) {
  final directory = _centralDirectory(zip);
  if (directory == null) throw const FormatException('no ZIP end record');
  final data = ByteData.sublistView(zip);
  int u16(int at) => data.getUint16(at, Endian.little);
  int u32(int at) => data.getUint32(at, Endian.little);

  final end = min(directory.offset + directory.size, zip.length);
  var at = directory.offset;
  var total = 0;
  while (at + 46 <= end && u32(at) == 0x02014b50) {
    final localOffset = u32(at + 42);
    if (localOffset == 0xFFFFFFFF) {
      throw const FormatException('ZIP64 member offsets are not read');
    }
    if (localOffset + 30 > zip.length) {
      throw const FormatException('ZIP local header out of range');
    }
    // ZipFile.read stops at a header without the local signature, having
    // read no name.
    if (u32(localOffset) == 0x04034b50) {
      total += u16(localOffset + 26) + u16(localOffset + 28);
      if (total > stopAbove) return total;
    }
    at += 46 + u16(at + 28) + u16(at + 30) + u16(at + 32);
  }
  return total;
}

/// The central directory's size and offset as `ZipDirectory.read` takes
/// them: from the end record, or the ZIP64 record a locator right before it
/// names. Null when there is no end record within reach.
({int size, int offset})? _centralDirectory(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  int u32(int at) {
    if (at < 0 || at + 4 > zip.length) {
      throw const FormatException('ZIP end record out of range');
    }
    return data.getUint32(at, Endian.little);
  }

  // Two halves, not getUint64, which the web build lacks. A value past 32
  // bits is past any cap or offset here, so it saturates rather than
  // wrapping negative.
  int u64(int at) => u32(at + 4) == 0 ? u32(at) : _past32Bits;

  final eocd = _findEndRecord(zip);
  if (eocd < 0) return null;
  var size = u32(eocd + 12);
  var offset = u32(eocd + 16);
  final locator = eocd - 20;
  if (locator >= 0 && u32(locator) == 0x07064b50) {
    final record = u64(locator + 8);
    if (u32(record) == 0x06064b50) {
      size = u64(record + 40);
      offset = u64(record + 48);
    }
  }
  return (size: size, offset: offset);
}

/// What [zipCentralDirectorySize] reads a 64-bit field past 32 bits as.
const _past32Bits = 0x1FFFFFFFFFFFFF;

/// The farthest from the end an end-of-central-directory record can start:
/// its 22 fixed bytes plus a comment of at most 0xFFFF bytes.
const _endRecordReach = 22 + 0xFFFF;

/// Where `ZipDirectory` finds the end-of-central-directory record: the
/// last signature its chunked backward search reaches, or -1 when none
/// starts within [_endRecordReach] of the end. Its search visits positions
/// in the same order, so a record it finds here is the one it finds.
int _findEndRecord(Uint8List zip) {
  if (zip.length <= 4) return -1;
  final nearest = zip.length - _endRecordReach;
  final data = ByteData.sublistView(zip);
  final length = zip.length - 4;
  const bufferSize = 1024;
  final chunkSize = length < bufferSize ? length : bufferSize;
  var start = length - chunkSize;
  while (start >= 0) {
    for (var at = chunkSize - 4; at >= 0; --at) {
      if (start + at < nearest) return -1;
      if (data.getUint32(start + at, Endian.little) == 0x06054b50) {
        return start + at;
      }
    }
    if (start > 0 && start < chunkSize) {
      start = 0;
    } else {
      start -= chunkSize;
    }
  }
  return -1;
}
