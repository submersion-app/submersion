import 'dart:typed_data';

/// [zip] with every member's central directory entry marked as a Unix
/// symbolic link: "made by" Unix (version byte 3) and mode `0xA1FF` (link,
/// rwx for all). Nothing else changes, so each member still holds its own
/// content. archive's `ZipDecoder` inflates such a member while listing the
/// archive and UTF-8 decodes it as the link's target, so a member whose
/// content is not UTF-8 makes that listing throw.
///
/// Walks the central directory from the end-of-central-directory record, so
/// member data that happens to hold a header signature is never touched.
/// For the plain, single-disk, non-ZIP64 archives `ZipEncoder` writes.
Uint8List markZipMembersAsUnixLinks(Uint8List zip) {
  final out = Uint8List.fromList(zip);
  final data = ByteData.sublistView(out);
  final eocd = _endOfCentralDirectory(data);
  final count = data.getUint16(eocd + 10, Endian.little);
  var offset = data.getUint32(eocd + 16, Endian.little);
  for (var n = 0; n < count; n++) {
    if (data.getUint32(offset, Endian.little) != 0x02014b50) {
      throw StateError('no central directory entry at $offset');
    }
    out[offset + 5] = 3; // version made by, high byte: Unix
    data.setUint32(offset + 38, 0xA1FF << 16, Endian.little); // attributes
    offset +=
        46 +
        data.getUint16(offset + 28, Endian.little) + // file name
        data.getUint16(offset + 30, Endian.little) + // extra field
        data.getUint16(offset + 32, Endian.little); // file comment
  }
  return out;
}

/// The offset of the end-of-central-directory record: the last 0x06054b50
/// whose comment length runs exactly to the end of the archive.
int _endOfCentralDirectory(ByteData data) {
  for (var i = data.lengthInBytes - 22; i >= 0; i--) {
    if (data.getUint32(i, Endian.little) == 0x06054b50 &&
        i + 22 + data.getUint16(i + 20, Endian.little) == data.lengthInBytes) {
      return i;
    }
  }
  throw StateError('no end-of-central-directory record');
}
