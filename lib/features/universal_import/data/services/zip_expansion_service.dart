import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/sync/changeset_log/sync_temp_dir.dart';
import 'package:submersion/core/utils/zip_listing.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';

/// Result of expanding a file selection that may contain ZIP archives.
class ArchiveExpansion {
  /// Importable file paths: original non-ZIP paths plus extracted members.
  final List<String> filePaths;

  /// Extracted photo paths keyed by the dive file's basename (without
  /// extension) they belong to. DiveCloud exports name photos with the
  /// dive's DUID prefix or place them in a folder named after the DUID.
  final Map<String, List<String>> photoPathsByBaseName;

  /// Photos in the archive that matched no dive file.
  final List<String> unmatchedPhotoPaths;

  /// Archive entries skipped as junk (hidden files, unsupported types).
  final int skippedEntryCount;

  /// Temp directories created to hold extracted members. Callers own their
  /// lifetime and must delete them once the extracted files are no longer
  /// needed (after import commit / wizard reset).
  final List<String> tempDirPaths;

  const ArchiveExpansion({
    required this.filePaths,
    this.photoPathsByBaseName = const {},
    this.unmatchedPhotoPaths = const [],
    this.skippedEntryCount = 0,
    this.tempDirPaths = const [],
  });
}

/// Expands ZIP archives at file-intake time so their members flow through
/// the normal detection/parse pipeline (a DiveCloud export ZIP becomes a
/// bulk batch of .zxu files plus a photo index; a Garmin Connect "Export
/// Original" ZIP becomes the one activity's .fit file).
class ZipExpansionService {
  const ZipExpansionService();

  /// Total uncompressed size cap: guards against zip bombs.
  static const maxUncompressedBytes = 500 * 1024 * 1024;

  static const _diveFileExtensions = {'.zxu', '.zxl', '.fit'};
  static const _photoExtensions = {'.jpg', '.jpeg', '.png', '.heic', '.heif'};

  /// True for any of the three ZIP signatures: `PK\x03\x04` (local file
  /// header, the normal case), `PK\x05\x06` (empty archive), and
  /// `PK\x07\x08` (spanned/data-descriptor). DiveCloud exports are always the
  /// first form; the others are accepted so an empty or unusual ZIP routes to
  /// expansion (and a clear "no importable files" / corrupt-archive error)
  /// instead of being mis-detected as some other format.
  static bool isZipBytes(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) return false;
    final b2 = bytes[2];
    final b3 = bytes[3];
    return (b2 == 0x03 && b3 == 0x04) ||
        (b2 == 0x05 && b3 == 0x06) ||
        (b2 == 0x07 && b3 == 0x08);
  }

  /// True only for `PK\x03\x04`, the local-file-header signature, meaning the
  /// archive claimed to carry at least one member. Length-guarded so it is
  /// safe on arbitrary input: [expandZipBytes] is public and must not depend
  /// on callers having run [isZipBytes] first.
  static bool _hasLocalFileHeader(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;

  /// Expands any ZIPs in [paths]; non-ZIP paths pass through unchanged and
  /// keep their position. Results from multiple ZIPs are merged.
  Future<ArchiveExpansion> expandAll(List<String> paths) async {
    final filePaths = <String>[];
    final photos = <String, List<String>>{};
    final unmatched = <String>[];
    final tempDirs = <String>[];
    var skipped = 0;

    for (final path in paths) {
      Uint8List header;
      try {
        header = await _readHeader(path);
      } catch (_) {
        filePaths.add(path); // unreadable: let downstream report the error
        continue;
      }
      if (!isZipBytes(header) || await isConsoleBundleFile(path)) {
        filePaths.add(path);
        continue;
      }
      final expansion = await expandZipFile(path, header: header);
      filePaths.addAll(expansion.filePaths);
      expansion.photoPathsByBaseName.forEach(
        (key, value) => (photos[key] ??= []).addAll(value),
      );
      unmatched.addAll(expansion.unmatchedPhotoPaths);
      tempDirs.addAll(expansion.tempDirPaths);
      skipped += expansion.skippedEntryCount;
    }

    return ArchiveExpansion(
      filePaths: filePaths,
      photoPathsByBaseName: photos,
      unmatchedPhotoPaths: unmatched,
      skippedEntryCount: skipped,
      tempDirPaths: tempDirs,
    );
  }

  /// Whether the ZIP at [path] holds a navigation console's files and nothing
  /// else (issue #5586). That is one route, imported whole by the route
  /// review: unpacked, its recording would lose its position and settings
  /// files. Only the archive's directory is read; no member is inflated.
  @visibleForTesting
  static Future<bool> isConsoleBundleFile(String path) async {
    InputFileStream? input;
    try {
      // Opened in here: the stream opens the file as it is made, and a file
      // gone since its header was read is passed on, not thrown.
      input = InputFileStream(path);
      return isSeacraftEncBundleMembers([
        for (final member in seacraftEncZipMembers(input)) member.name,
      ]);
    } catch (_) {
      // Unreadable: expanding it reports why.
      return false;
    } finally {
      await input?.close();
    }
  }

  /// Extracts the ZIP archive at [path] to a temp directory and classifies
  /// members into dive files and photos.
  ///
  /// Reads the archive straight from the file: only the central directory is
  /// parsed up front, and each member is inflated into its output file and
  /// released before the next, so memory holds at most the member being
  /// written rather than the whole archive plus every extracted member
  /// (issue #4248). [header] is the file's first bytes when the caller
  /// already read them.
  ///
  /// Throws [FormatException] when the archive cannot be read (corrupt or
  /// password-protected) or exceeds [maxUncompressedBytes].
  Future<ArchiveExpansion> expandZipFile(
    String path, {
    Uint8List? header,
  }) async {
    final signature = header ?? await _readHeader(path);
    return withArchiveFile(
      path,
      (archive) => _expandArchive(archive, p.basename(path), signature),
    );
  }

  /// Extracts [bytes] (a ZIP archive) to a temp directory and classifies
  /// members into dive files and photos. Used when the archive only exists
  /// in memory (drag-and-drop and share intents hand over bytes).
  ///
  /// Throws [FormatException] when the archive cannot be read (corrupt or
  /// password-protected) or exceeds [maxUncompressedBytes].
  Future<ArchiveExpansion> expandZipBytes(
    Uint8List bytes,
    String archiveName,
  ) async {
    final archive = _decode(
      () => listZipMembers(InputMemoryStream(bytes)),
      archiveName,
    );
    return _expandArchive(archive, archiveName, bytes);
  }

  /// Opens the ZIP at [path] as a file-backed [Archive], runs [use] on it,
  /// and closes the file afterwards, also when [use] throws.
  ///
  /// The archive's members reference byte ranges of the open file rather
  /// than copies, so the compressed archive is never loaded whole. They are
  /// listed from the central directory alone ([listZipMembers]), so nothing
  /// is inflated before the size cap is checked (issue #5755).
  @visibleForTesting
  static Future<T> withArchiveFile<T>(
    String path,
    Future<T> Function(Archive archive) use,
  ) async {
    final input = InputFileStream(path);
    try {
      final archive = _decode(() => listZipMembers(input), p.basename(path));
      return await use(archive);
    } finally {
      await input.close();
    }
  }

  /// Inflates [entry] into the file at [outPath].
  ///
  /// [ArchiveFile.readBytes] would cache the inflated member on the entry for
  /// as long as the archive lives, so every extracted member would stay in
  /// memory until extraction ends. [ArchiveFile.writeContent] decompresses
  /// into the output instead and caches nothing, so at most the member being
  /// written is in memory at a time.
  @visibleForTesting
  static Future<void> writeEntryToFile(
    ArchiveFile entry,
    String outPath,
  ) async {
    // Size the write buffer to the member, as archive's own
    // extractArchiveToDisk does: a few-KB dive file needs no 1 MiB buffer.
    final output = OutputFileStream(
      outPath,
      bufferSize: entry.size.clamp(1, OutputFileStream.kDefaultBufferSize),
    );
    try {
      entry.writeContent(output);
    } finally {
      await output.close();
    }
  }

  static Future<Uint8List> _readHeader(String path) async {
    final raf = await File(path).open();
    // close in finally so a failed read never leaks the descriptor.
    try {
      return await raf.read(4);
    } finally {
      await raf.close();
    }
  }

  static Archive _decode(Archive Function() decode, String archiveName) {
    try {
      return decode();
    } catch (e) {
      throw FormatException(
        'Could not read archive "$archiveName" '
        '(corrupt or password-protected): $e',
      );
    }
  }

  /// Validates [archive] and extracts it. [signature] holds at least the
  /// archive's first bytes, used to tell corruption from an empty archive.
  Future<ArchiveExpansion> _expandArchive(
    Archive archive,
    String archiveName,
    Uint8List signature,
  ) async {
    // archive 4.x stopped throwing on a truncated or corrupt ZIP: ZipDirectory
    // tolerates the damage and returns zero entries. A local-file-header
    // signature (PK\x03\x04) means the archive claimed to carry members, so an
    // empty decode is corruption rather than an empty archive. A legitimately
    // empty ZIP (PK\x05\x06) still falls through to the "no importable files"
    // path below.
    if (archive.isEmpty && _hasLocalFileHeader(signature)) {
      throw FormatException(
        'Could not read archive "$archiveName" '
        '(corrupt or password-protected)',
      );
    }

    var totalSize = 0;
    for (final entry in archive) {
      if (entry.isFile) totalSize += entry.size;
    }
    if (totalSize > maxUncompressedBytes) {
      throw FormatException(
        'Archive "$archiveName" is too large to expand '
        '(${totalSize ~/ (1024 * 1024)} MB uncompressed)',
      );
    }

    // Extract under the app-container temp dir, never /tmp: a sandboxed or
    // hardened-runtime macOS build is denied Directory.systemTemp and would
    // hit EPERM (issue #509). resolveSyncTempDir falls back to systemTemp only
    // in unit tests where the path_provider channel is absent.
    final tempRoot = await resolveSyncTempDir();
    final tempDir = await tempRoot.createTemp('submersion_zip_');
    try {
      return await _extractInto(tempDir, archive);
    } catch (_) {
      // A mid-extraction failure (e.g. disk full) must not orphan the temp
      // directory. Best-effort remove, then rethrow.
      try {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      } catch (_) {
        // ignore: nothing more we can do about a failed cleanup.
      }
      rethrow;
    }
  }

  Future<ArchiveExpansion> _extractInto(
    Directory tempDir,
    Archive archive,
  ) async {
    final diveFiles = <String, String>{}; // baseName -> extracted path
    final photoEntries = <({String entryName, String extractedPath})>[];
    var skipped = 0;

    for (final entry in archive) {
      if (!entry.isFile) continue;
      final name = entry.name;
      final segments = p.split(name);
      if (segments.any((s) => s.startsWith('.') || s == '__MACOSX')) {
        skipped++;
        continue;
      }
      final ext = p.extension(name).toLowerCase();
      final isDiveFile = _diveFileExtensions.contains(ext);
      final isPhoto = _photoExtensions.contains(ext);
      if (!isDiveFile && !isPhoto) {
        skipped++;
        continue;
      }
      // Flatten to the basename; disambiguate collisions with a counter.
      var outName = p.basename(name);
      var outPath = p.join(tempDir.path, outName);
      var counter = 1;
      while (File(outPath).existsSync()) {
        outName =
            '${p.basenameWithoutExtension(name)}_${counter++}${p.extension(name)}';
        outPath = p.join(tempDir.path, outName);
      }
      await writeEntryToFile(entry, outPath);

      if (isDiveFile) {
        diveFiles[p.basenameWithoutExtension(outName)] = outPath;
      } else {
        photoEntries.add((entryName: name, extractedPath: outPath));
      }
    }

    // Match photos to dive files: parent-folder name first, then longest
    // dive-file basename that prefixes the photo's own basename.
    final photos = <String, List<String>>{};
    final unmatched = <String>[];
    final baseNames = diveFiles.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final photo in photoEntries) {
      final parentName = p.basename(p.dirname(photo.entryName));
      final photoBase = p.basenameWithoutExtension(photo.entryName);
      String? match;
      if (diveFiles.containsKey(parentName)) {
        match = parentName;
      } else {
        for (final base in baseNames) {
          if (photoBase.startsWith(base)) {
            match = base;
            break;
          }
        }
      }
      if (match != null) {
        (photos[match] ??= []).add(photo.extractedPath);
      } else {
        unmatched.add(photo.extractedPath);
      }
    }

    // No dive files means nothing to import — any extracted photos are
    // unattachable without a dive. Remove the temp dir now and report no
    // temp dirs so a cancelled/empty import leaves nothing behind.
    if (diveFiles.isEmpty) {
      try {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      } catch (_) {
        // ignore: best-effort cleanup.
      }
      return ArchiveExpansion(filePaths: const [], skippedEntryCount: skipped);
    }

    return ArchiveExpansion(
      filePaths: diveFiles.values.toList(),
      photoPathsByBaseName: photos,
      unmatchedPhotoPaths: unmatched,
      skippedEntryCount: skipped,
      tempDirPaths: [tempDir.path],
    );
  }
}
