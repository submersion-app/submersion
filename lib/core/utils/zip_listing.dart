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
