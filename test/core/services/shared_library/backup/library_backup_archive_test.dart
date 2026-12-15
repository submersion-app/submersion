import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/shared_library/backup/library_backup_archive.dart';
import 'package:submersion/core/services/shared_library/crypto/library_signer.dart';
import 'package:submersion/core/utils/zip_listing.dart';

import '../../../../helpers/zip_unix_links.dart';

void main() {
  late LibrarySigningKey key;

  setUpAll(() async => key = await LibrarySigner.generate());

  Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

  final files = {
    'submersion-shared-library.json': b('{"id":"L"}'),
    'roles.json': b('{"owners":["m"]}'),
    'sites/site-s1.json': b('{"id":"s1"}'),
    'members/member-m.json': b('{"displayName":"Ann"}'),
  };

  LibraryBackupHeader header() => LibraryBackupHeader(
    backupId: 'b1',
    libraryId: 'L',
    name: 'Reef Survey',
    createdAt: DateTime.utc(2026, 10, 12, 9),
    createdBy: 'm',
    createdByKey: key.publicKey,
    appVersion: '1.8.3',
    automatic: false,
    note: 'before the trip',
    siteCount: 1,
    memberCount: 1,
  );

  test('a backup round trips its files and header', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    final read = await LibraryBackupArchive.read(zip);
    expect(read.header.note, 'before the trip');
    expect(read.header.siteCount, 1);
    expect(read.files.keys.toSet(), files.keys.toSet());
    expect(utf8.decode(read.files['sites/site-s1.json']!), '{"id":"s1"}');
  });

  Uint8List rewritten(
    Uint8List zip,
    Uint8List Function(String name, Uint8List bytes) change,
  ) {
    final archive = ZipDecoder().decodeBytes(zip);
    final out = Archive();
    for (final f in archive.files) {
      out.addFile(ArchiveFile.bytes(f.name, change(f.name, f.content)));
    }
    return ZipEncoder().encodeBytes(out);
  }

  test('a changed file is refused', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    final tampered = rewritten(
      zip,
      (name, bytes) => name == 'sites/site-s1.json' ? b('{"id":"sX"}') : bytes,
    );
    await expectLater(
      LibraryBackupArchive.read(tampered),
      throwsA(
        isA<BackupRefusedError>().having((e) => e.reason, 'reason', 'hash'),
      ),
    );
  });

  test('an edited header is refused', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    final tampered = rewritten(zip, (name, bytes) {
      if (name != LibraryBackupArchive.headerFile) return bytes;
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      return b(jsonEncode({...json, 'note': 'changed'}));
    });
    await expectLater(
      LibraryBackupArchive.read(tampered),
      throwsA(
        isA<BackupRefusedError>().having(
          (e) => e.reason,
          'reason',
          'signature',
        ),
      ),
    );
  });

  test('a zip that is no backup is refused', () async {
    final other = Archive()..addFile(ArchiveFile.bytes('x.txt', b('hi')));
    await expectLater(
      LibraryBackupArchive.read(ZipEncoder().encodeBytes(other)),
      throwsA(
        isA<BackupRefusedError>().having(
          (e) => e.reason,
          'reason',
          'notABackup',
        ),
      ),
    );
    await expectLater(
      LibraryBackupArchive.read(b('not a zip')),
      throwsA(isA<BackupRefusedError>()),
    );
  });

  test('the content hash does not depend on entry order', () {
    final reversed = Map.fromEntries(files.entries.toList().reversed);
    expect(
      LibraryBackupArchive.contentHash(files),
      LibraryBackupArchive.contentHash(reversed),
    );
  });

  test('members marked as Unix links are read as plain files', () async {
    // Not UTF-8: listing the archive must not decode it as a link target
    // (#5755). The read never parses a library file, only hashes it.
    final notUtf8 = {...files, 'sites/site-s2.json': Uint8List(4)..[0] = 0xFF};
    final zip = await LibraryBackupArchive.build(
      files: notUtf8,
      header: header(),
      key: key,
    );

    final read = await LibraryBackupArchive.read(
      markZipMembersAsUnixLinks(zip),
    );

    expect(read.files['sites/site-s2.json'], notUtf8['sites/site-s2.json']);
    expect(read.header.backupId, 'b1');
  });

  Matcher refused(String reason) => throwsA(
    isA<BackupRefusedError>().having((e) => e.reason, 'reason', reason),
  );

  // 70000 bytes of one letter: deflates to almost nothing.
  final big = {...files, 'sites/site-big.json': b('A' * 70000)};

  test('a backup larger than the cap is refused before inflating', () async {
    final zip = await LibraryBackupArchive.build(
      files: big,
      header: header(),
      key: key,
    );

    await expectLater(
      LibraryBackupArchive.read(zip, maxBytes: 65536),
      refused('tooLarge'),
    );
    final read = await LibraryBackupArchive.read(zip, maxBytes: 80000);
    expect(read.files['sites/site-big.json']!.length, 70000);
  });

  test('a header larger than its own cap is refused', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: LibraryBackupHeader(
        backupId: 'b1',
        libraryId: 'L',
        createdAt: DateTime.utc(2026, 10, 12, 9),
        createdBy: 'm',
        createdByKey: key.publicKey,
        appVersion: '1.8.3',
        automatic: false,
        note: 'n' * 4096,
        siteCount: 1,
        memberCount: 1,
      ),
      key: key,
    );

    await expectLater(
      LibraryBackupArchive.read(zip, maxHeaderBytes: 2048),
      refused('tooLarge'),
    );
    expect((await LibraryBackupArchive.read(zip)).header.note, hasLength(4096));
  });

  test('a member that understates its size is stopped at the cap', () async {
    final zip = await LibraryBackupArchive.build(
      files: big,
      header: header(),
      key: key,
    );
    // Every little-endian 70000 (0x00011170) is the member's declared size,
    // in its local header and its directory entry; claim 10 bytes instead.
    var patched = 0;
    for (var i = 0; i + 4 <= zip.length; i++) {
      if (zip[i] == 0x70 &&
          zip[i + 1] == 0x11 &&
          zip[i + 2] == 0x01 &&
          zip[i + 3] == 0x00) {
        zip
          ..[i] = 10
          ..[i + 1] = 0
          ..[i + 2] = 0;
        patched++;
      }
    }
    expect(patched, greaterThanOrEqualTo(2));

    await expectLater(
      LibraryBackupArchive.read(zip, maxBytes: 65536),
      refused('tooLarge'),
    );
  });

  test('declared sizes that would overflow a sum are refused', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    // Two members claiming 2^62 bytes each sum past any cap without
    // wrapping, since each is checked against what the cap has left.
    expect(
      LibraryBackupArchive.fitsCap([1 << 62, 1 << 62, 1 << 62], 1 << 20),
      isFalse,
    );
    expect(LibraryBackupArchive.fitsCap([-1], 1 << 20), isFalse);
    expect(LibraryBackupArchive.fitsCap([1 << 19, 1 << 19], 1 << 20), isTrue);
    expect((await LibraryBackupArchive.read(zip)).files, hasLength(4));
  });

  test('a listing past its cap is refused before listing', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    // The directory plus each local-header name the listing reads.
    final size =
        zipCentralDirectorySize(zip)! +
        zipLocalHeaderBytes(zip, stopAbove: 1 << 30);
    expect(size, greaterThan(0));

    await expectLater(
      LibraryBackupArchive.read(zip, maxDirectoryBytes: size - 1),
      refused('tooLarge'),
    );
    expect(
      (await LibraryBackupArchive.read(zip, maxDirectoryBytes: size)).files,
      hasLength(4),
    );
  });

  test('end records pointing outside the file are refused', () async {
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    // A ZIP64 locator before the end record, naming a record far past the
    // end of the file.
    final eocd = zip.length - 22;
    final locator = ByteData(20)
      ..setUint32(0, 0x07064b50, Endian.little)
      ..setUint32(8, 0x7FFFFFFF, Endian.little);
    final broken = Uint8List.fromList([
      ...zip.sublist(0, eocd),
      ...locator.buffer.asUint8List(),
      ...zip.sublist(eocd),
    ]);

    await expectLater(LibraryBackupArchive.read(broken), refused('notABackup'));
  });

  test('a member whose deflate data is corrupt is refused', () async {
    final zip = await LibraryBackupArchive.build(
      files: big,
      header: header(),
      key: key,
    );
    final listed = ZipDirectory()..read(InputMemoryStream(zip));
    final entry = listed.fileHeaders.firstWhere(
      (h) => h.filename == 'sites/site-big.json',
    );
    // The member's data starts after its 30-byte local header and name
    // (ZipEncoder writes no extra field).
    final at = entry.localHeaderOffset + 30 + entry.filename.length;
    final broken = Uint8List.fromList(zip)..[at] = 0xFF;

    await expectLater(LibraryBackupArchive.read(broken), refused('notABackup'));
  });

  group('build refuses a backup read would refuse', () {
    test('past the total cap', () async {
      await expectLater(
        LibraryBackupArchive.build(
          files: big,
          header: header(),
          key: key,
          maxBytes: 65536,
        ),
        throwsA(isA<LibraryTooLargeToBackUpError>()),
      );
    });

    test('past the header cap', () async {
      await expectLater(
        LibraryBackupArchive.build(
          files: files,
          header: header(),
          key: key,
          maxHeaderBytes: 16,
        ),
        throwsA(isA<LibraryTooLargeToBackUpError>()),
      );
    });

    test('past the central directory cap', () async {
      await expectLater(
        LibraryBackupArchive.build(
          files: files,
          header: header(),
          key: key,
          maxDirectoryBytes: 64,
        ),
        throwsA(isA<LibraryTooLargeToBackUpError>()),
      );
    });
  });

  test('local-header names count toward the listing cap', () async {
    // Listing reads each entry's local-header name as well as the
    // directory, so a cap that holds the directory alone can still refuse.
    final zip = await LibraryBackupArchive.build(
      files: files,
      header: header(),
      key: key,
    );
    final local = await LibraryBackupArchive.build(
      files: {'sites/site-${'x' * 4000}.json': b('{}')},
      header: header(),
      key: key,
    );
    expect(zipLocalHeaderBytes(local, stopAbove: 1 << 30), greaterThan(4000));

    await expectLater(
      LibraryBackupArchive.read(
        local,
        maxDirectoryBytes: zipCentralDirectorySize(local)! + 4000,
      ),
      refused('tooLarge'),
    );
    expect((await LibraryBackupArchive.read(zip)).files, hasLength(4));
  });
}
