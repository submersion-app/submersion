import 'dart:typed_data';

/// [zip] with every member's central directory entry marked as a Unix
/// symbolic link: "made by" Unix (version byte 3) and mode `0xA1FF` (link,
/// rwx for all). Nothing else changes, so each member still holds its own
/// content. archive's `ZipDecoder` inflates such a member while listing the
/// archive and UTF-8 decodes it as the link's target, so a member whose
/// content is not UTF-8 makes that listing throw.
Uint8List markZipMembersAsUnixLinks(Uint8List zip) {
  final out = Uint8List.fromList(zip);
  final data = ByteData.sublistView(out);
  for (var i = 0; i + 46 <= out.length; i++) {
    if (data.getUint32(i, Endian.little) != 0x02014b50) continue;
    out[i + 5] = 3; // version made by, high byte: Unix
    data.setUint32(i + 38, 0xA1FF << 16, Endian.little); // external attributes
  }
  return out;
}
