import 'package:image/image.dart' as img;

/// The most EXIF one JPEG APP1 segment holds: its 16-bit length counts
/// itself (2) and the "Exif\0\0" header (6) as well.
const _maxApp1Exif = 0xffff - 8;

/// [source]'s EXIF made safe to carry into a re-encoded JPEG of the same
/// photo, or null when there is none to carry.
///
/// Used by the share sheet's colour-corrected copy (issue #3520) and by a
/// compressed upload (issue #5985), both of which decode the photo upright
/// and write new pixels.
///
/// The embedded thumbnail (IFD1) and the maker notes are dropped: the image
/// package copies their offsets but not the bytes they point at, so in the
/// new file they would point at nothing. Orientation becomes 1, since the
/// pixels are already upright. If what is left still does not fit one APP1
/// segment, the copy goes without EXIF rather than as a broken file.
img.ExifData? carriedExif(img.ExifData? source) {
  if (source == null || source.isEmpty) return null;
  final exif = img.ExifData.from(source)..directories.remove('ifd1');
  exif.imageIfd.orientation = 1;
  if (exif.imageIfd.sub.containsKey('exif')) exif.exifIfd[0x927c] = null;
  final out = img.OutputBuffer();
  exif.write(out);
  return out.length <= _maxApp1Exif ? exif : null;
}
