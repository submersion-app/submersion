import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'package:submersion/core/services/shared_library/crypto/canonical_json.dart';
import 'package:submersion/core/services/shared_library/crypto/library_signer.dart';
import 'package:submersion/core/services/shared_library/shared_library_models.dart';
import 'package:submersion/core/utils/zip_member_inflate.dart';
import 'package:submersion/core/utils/zip_listing.dart';

/// A backup a device will not trust: [reason] is `notABackup`, `hash` (a
/// file changed), `signature` (the header changed or is not its
/// creator's), `otherLibrary` (a backup of another library), `creator`
/// (made by someone this device does not trust as an owner) or `tooLarge`
/// (it would expand past what a device reads of a backup).
class BackupRefusedError implements Exception {
  const BackupRefusedError(this.reason);

  final String reason;

  @override
  String toString() => 'BackupRefusedError($reason)';
}

/// A library too large to back up: its backup would pass the caps
/// [LibraryBackupArchive.read] applies, so no device could restore it
/// (issue #5759). Nothing is saved or uploaded.
class LibraryTooLargeToBackUpError implements Exception {
  const LibraryTooLargeToBackUpError();

  @override
  String toString() => 'LibraryTooLargeToBackUpError';
}

/// `backup.json`: what a library backup holds and who made it (issue
/// #2567), signed by its creator over a hash of every file.
class LibraryBackupHeader {
  const LibraryBackupHeader({
    required this.backupId,
    required this.libraryId,
    this.name,
    required this.createdAt,
    required this.createdBy,
    required this.createdByKey,
    required this.appVersion,
    this.formatVersion = SharedLibraryLayout.formatVersion,
    required this.automatic,
    this.note = '',
    required this.siteCount,
    required this.memberCount,
    this.documentCount,
    this.contentSha256 = '',
    this.signature,
  });

  final String backupId;
  final String libraryId;

  /// Omitted for an encrypted library, whose name is sealed.
  final String? name;
  final DateTime createdAt;
  final String createdBy;
  final String createdByKey;
  final String appVersion;
  final int formatVersion;
  final bool automatic;
  final String note;
  final int siteCount;
  final int memberCount;

  /// Shared documents held (issue #4713); null in a backup an older app
  /// made, which a restore then leaves documents alone for.
  final int? documentCount;
  final String contentSha256;
  final String? signature;

  Map<String, dynamic> unsignedJson() => {
    'backupId': backupId,
    'libraryId': libraryId,
    'name': ?name,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'createdBy': createdBy,
    'createdByKey': createdByKey,
    'appVersion': appVersion,
    'formatVersion': formatVersion,
    'automatic': automatic,
    'note': note,
    'siteCount': siteCount,
    'memberCount': memberCount,
    'documentCount': ?documentCount,
    'contentSha256': contentSha256,
  };

  Map<String, dynamic> toJson() => {...unsignedJson(), 'signature': ?signature};

  factory LibraryBackupHeader.fromJson(Map<String, dynamic> json) =>
      LibraryBackupHeader(
        backupId: json['backupId'] as String,
        libraryId: json['libraryId'] as String,
        name: json['name'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
        createdBy: json['createdBy'] as String,
        createdByKey: json['createdByKey'] as String,
        appVersion: (json['appVersion'] as String?) ?? '',
        formatVersion: (json['formatVersion'] as num?)?.toInt() ?? 0,
        automatic: json['automatic'] == true,
        note: (json['note'] as String?) ?? '',
        siteCount: (json['siteCount'] as num?)?.toInt() ?? 0,
        memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
        documentCount: (json['documentCount'] as num?)?.toInt(),
        contentSha256: (json['contentSha256'] as String?) ?? '',
        signature: json['signature'] as String?,
      );

  LibraryBackupHeader copyWith({String? contentSha256, String? signature}) =>
      LibraryBackupHeader(
        backupId: backupId,
        libraryId: libraryId,
        name: name,
        createdAt: createdAt,
        createdBy: createdBy,
        createdByKey: createdByKey,
        appVersion: appVersion,
        formatVersion: formatVersion,
        automatic: automatic,
        note: note,
        siteCount: siteCount,
        memberCount: memberCount,
        documentCount: documentCount,
        contentSha256: contentSha256 ?? this.contentSha256,
        signature: signature ?? this.signature,
      );
}

/// What a backup file holds once checked.
class LibraryBackupContents {
  const LibraryBackupContents({required this.header, required this.files});

  final LibraryBackupHeader header;

  /// Stored bytes by path inside the library, still sealed when the
  /// library was encrypted.
  final Map<String, Uint8List> files;
}

/// A zip of a library's stored files plus a signed `backup.json`.
abstract final class LibraryBackupArchive {
  static const headerFile = 'backup.json';

  /// The most a backup's members may expand to in all, header included.
  /// A backup holds only JSON cards and key files, a few KB each, so this
  /// leaves room for tens of thousands of sites (issue #5759).
  static const maxBytes = 512 * 1024 * 1024;

  /// The most `backup.json` may expand to: a header and a note.
  static const maxHeaderBytes = 1024 * 1024;

  /// The most listing a backup may read: its central directory plus every
  /// local-header name and extra field the listing reads, since listing
  /// costs several objects per entry and a name per entry. About 200,000
  /// files fit, an entry naming a site or member taking some 150 bytes.
  static const maxDirectoryBytes = 32 * 1024 * 1024;

  /// What listing [zip] reads ([maxDirectoryBytes]), or null when it has no
  /// end record. Stops counting once past [cap]. Throws [FormatException]
  /// for end records or entries that point outside [zip].
  static int? _listingBytes(Uint8List zip, int cap) {
    final directory = zipCentralDirectorySize(zip);
    if (directory == null) return null;
    if (directory > cap) return directory;
    return directory + zipLocalHeaderBytes(zip, stopAbove: cap - directory);
  }

  /// Whether [sizes], each as an archive declares it, fit in [cap] in all.
  /// Each is checked against what the cap has left, so sizes near the top
  /// of what a ZIP64 entry holds cannot wrap a running sum back under it.
  static bool fitsCap(Iterable<int> sizes, int cap) {
    var left = cap;
    for (final size in sizes) {
      if (size < 0 || size > left) return false;
      left -= size;
    }
    return true;
  }

  static const _rootFiles = {
    SharedLibraryLayout.manifestFile,
    SharedLibraryLayout.keyslotsFile,
    SharedLibraryLayout.infoFile,
    SharedLibraryLayout.rolesFile,
  };

  // Any id that stays one segment: no separator, control character or
  // `..` (checked below), which is all that keeps a file in its folder.
  static final _kindFile = RegExp(
    r'^(members/member|sites/site|suggestions/suggestion|'
    r'documents/document)-'
    r'[^/\\\x00-\x1f]+\.json$',
  );

  /// A list of earlier keys, named for the key that seals it (a UUID).
  static final _previousKeys = RegExp(
    '^${SharedLibraryLayout.previousKeysPrefix}[0-9a-f-]{36}\\.bin\$',
  );

  /// Whether [path] is one of a library's own files: a root file it keeps,
  /// or a member card, site document, suggestion or shared document whose
  /// id stays in its folder. Page files are never in a backup (issue #4713).
  static bool isLibraryFile(String path) =>
      _rootFiles.contains(path) ||
      _previousKeys.hasMatch(path) ||
      (_kindFile.hasMatch(path) && !path.contains('..'));

  /// SHA-256 over every path in sorted order, each followed by a zero byte
  /// and the SHA-256 of its bytes.
  static String contentHash(Map<String, Uint8List> files) {
    final paths = files.keys.toList()..sort();
    final out = BytesBuilder(copy: false);
    for (final path in paths) {
      out
        ..add(utf8.encode(path))
        ..addByte(0)
        ..add(sha256.convert(files[path]!).bytes);
    }
    return sha256.convert(out.takeBytes()).toString();
  }

  /// A signed backup of [files]. Throws [LibraryTooLargeToBackUpError]
  /// rather than make one [read] would refuse under the same caps, so a
  /// library too large to restore is never saved or uploaded as a backup.
  static Future<Uint8List> build({
    required Map<String, Uint8List> files,
    required LibraryBackupHeader header,
    required LibrarySigningKey key,
    int maxBytes = LibraryBackupArchive.maxBytes,
    int maxHeaderBytes = LibraryBackupArchive.maxHeaderBytes,
    int maxDirectoryBytes = LibraryBackupArchive.maxDirectoryBytes,
  }) async {
    // The files alone, before hashing them: the header is checked once
    // signed, below.
    if (!fitsCap([for (final bytes in files.values) bytes.length], maxBytes)) {
      throw const LibraryTooLargeToBackUpError();
    }
    final hashed = header.copyWith(contentSha256: contentHash(files));
    final signed = hashed.copyWith(
      signature: await LibrarySigner.sign(
        key,
        utf8.encode(canonicalJson(hashed.unsignedJson())),
      ),
    );
    final headerBytes = utf8.encode(jsonEncode(signed.toJson()));
    if (headerBytes.length > maxHeaderBytes ||
        !fitsCap([
          for (final bytes in files.values) bytes.length,
          headerBytes.length,
        ], maxBytes)) {
      throw const LibraryTooLargeToBackUpError();
    }
    final archive = Archive();
    for (final e in files.entries) {
      archive.addFile(ArchiveFile.bytes(e.key, e.value));
    }
    archive.addFile(ArchiveFile.bytes(headerFile, headerBytes));
    final zip = ZipEncoder().encodeBytes(archive);
    if (_listingBytes(zip, maxDirectoryBytes)! > maxDirectoryBytes) {
      throw const LibraryTooLargeToBackUpError();
    }
    return zip;
  }

  /// The checked contents of [zip]; throws [BackupRefusedError].
  ///
  /// Nothing is listed until what listing reads fits [maxDirectoryBytes],
  /// and nothing inflated until the sizes the archive declares fit
  /// [maxBytes] in all and [maxHeaderBytes] for the header. Each member then
  /// inflates no further than what those caps have left, so a member that
  /// understates its size is stopped too (issue #5759).
  static Future<LibraryBackupContents> read(
    Uint8List zip, {
    int maxBytes = LibraryBackupArchive.maxBytes,
    int maxHeaderBytes = LibraryBackupArchive.maxHeaderBytes,
    int maxDirectoryBytes = LibraryBackupArchive.maxDirectoryBytes,
  }) async {
    final int? listingBytes;
    try {
      listingBytes = _listingBytes(zip, maxDirectoryBytes);
    } on FormatException {
      throw const BackupRefusedError('notABackup');
    }
    // No end record: not a ZIP, refused without listing it.
    if (listingBytes == null) throw const BackupRefusedError('notABackup');
    if (listingBytes > maxDirectoryBytes) {
      throw const BackupRefusedError('tooLarge');
    }
    final Archive archive;
    try {
      // Listed, not decoded: nothing is inflated before the checks below,
      // a member marked as a Unix link included (issue #5755).
      archive = listZipMembers(InputMemoryStream(zip));
    } catch (_) {
      throw const BackupRefusedError('notABackup');
    }
    final members = archive.files.where((f) => f.isFile).toList();
    final headers = members.where((f) => f.name == headerFile);
    if (!fitsCap(members.map((f) => f.size), maxBytes) ||
        !fitsCap(headers.map((f) => f.size), maxHeaderBytes)) {
      throw const BackupRefusedError('tooLarge');
    }
    // Restore writes these into storage: only the library's own files.
    // Checked for every member before any is inflated.
    if (members.any((f) => f.name != headerFile && !isLibraryFile(f.name))) {
      throw const BackupRefusedError('notABackup');
    }
    final files = <String, Uint8List>{};
    Map<String, dynamic>? headerJson;
    var inflated = 0;
    for (final f in members) {
      final isHeader = f.name == headerFile;
      final left = maxBytes - inflated;
      final bytes = _inflate(
        f,
        isHeader && maxHeaderBytes < left ? maxHeaderBytes : left,
      );
      inflated += bytes.length;
      if (isHeader) {
        try {
          final decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is Map<String, dynamic>) headerJson = decoded;
        } on FormatException {
          throw const BackupRefusedError('notABackup');
        }
      } else {
        files[f.name] = bytes;
      }
    }
    final LibraryBackupHeader header;
    try {
      if (headerJson == null) throw const FormatException('no header');
      header = LibraryBackupHeader.fromJson(headerJson);
    } on Object {
      throw const BackupRefusedError('notABackup');
    }
    // Both ids name local files and folders: nothing that could leave them.
    if (!SharedLibraryLayout.isValidLibraryId(header.backupId) ||
        !SharedLibraryLayout.isValidLibraryId(header.libraryId)) {
      throw const BackupRefusedError('notABackup');
    }
    if (contentHash(files) != header.contentSha256) {
      throw const BackupRefusedError('hash');
    }
    final ok = await LibrarySigner.verify(
      publicKey: header.createdByKey,
      message: utf8.encode(canonicalJson(header.unsignedJson())),
      signature: header.signature,
    );
    if (!ok) throw const BackupRefusedError('signature');
    return LibraryBackupContents(header: header, files: files);
  }

  /// [f]'s bytes, inflated no further than [limit].
  static Uint8List _inflate(ArchiveFile f, int limit) {
    try {
      return inflateZipMember(f, maxBytes: limit);
    } on OutputLimitExceeded {
      throw const BackupRefusedError('tooLarge');
    } catch (_) {
      throw const BackupRefusedError('notABackup');
    }
  }
}
