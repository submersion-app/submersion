import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/zip_listing.dart';

import '../../helpers/zip_unix_links.dart';

Uint8List _zip(
  Map<String, List<int>> files, {
  List<String> folders = const [],
}) {
  final archive = Archive();
  for (final folder in folders) {
    archive.addFile(ArchiveFile.directory(folder));
  }
  for (final e in files.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, e.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  test('lists files and folders with their declared sizes', () {
    final archive = listZipMembers(
      InputMemoryStream(
        _zip(
          {
            'a/dive.zxu': [1, 2, 3],
            'b.txt': [4],
          },
          folders: ['a/'],
        ),
      ),
    );

    expect(archive.map((e) => e.name), ['a/', 'a/dive.zxu', 'b.txt']);
    expect(archive.findFile('a/')!.isFile, isFalse);
    expect(archive.findFile('a/dive.zxu')!.size, 3);
    expect(archive.findFile('a/dive.zxu')!.readBytes(), [1, 2, 3]);
  });

  test('a member marked as a Unix link is listed, not inflated', () {
    final notUtf8 = [0xFF, 0xFE, 0x00, 0x41];
    final zip = markZipMembersAsUnixLinks(_zip({'dive.zxu': notUtf8}));

    // The decoder this replaces inflates and UTF-8 decodes the member.
    expect(() => ZipDecoder().decodeBytes(zip), throwsFormatException);

    final entry = listZipMembers(InputMemoryStream(zip)).single;
    expect(entry.isFile, isTrue);
    expect(entry.isSymbolicLink, isFalse);
    expect(entry.readBytes(), notUtf8);
  });

  test('bytes with no ZIP structure list as an empty archive', () {
    final archive = listZipMembers(
      InputMemoryStream(Uint8List.fromList('not a zip at all'.codeUnits)),
    );
    expect(archive, isEmpty);
  });

  test('marking links leaves member data alone', () {
    // A stored member whose bytes hold the central directory signature, so
    // a scan of the whole file would rewrite them.
    final data = [0x50, 0x4B, 0x01, 0x02, ...List.filled(60, 0x41)];
    final zip = ZipEncoder().encodeBytes(
      Archive()..addFile(
        ArchiveFile.bytes('dive.zxu', data)..compression = CompressionType.none,
      ),
    );

    final entry = listZipMembers(
      InputMemoryStream(markZipMembersAsUnixLinks(zip)),
    ).single;

    expect(entry.mode & 0xF000, 0xA000);
    expect(entry.readBytes(), data);
  });

  test('a repeated name keeps the content ZipDecoder keeps', () {
    // Two stored members, then the second renamed (same length) to the
    // first's name in its local and central headers.
    final zip = ZipEncoder().encodeBytes(
      Archive()
        ..addFile(
          ArchiveFile.bytes('a.json', [1, 1, 1])
            ..compression = CompressionType.none,
        )
        ..addFile(
          ArchiveFile.bytes('b.json', [2, 2, 2])
            ..compression = CompressionType.none,
        ),
    );
    final duplicated = Uint8List.fromList(zip);
    for (var i = 0; i + 6 <= duplicated.length; i++) {
      if (String.fromCharCodes(duplicated.sublist(i, i + 6)) == 'b.json') {
        duplicated[i] = 0x61; // 'a'
      }
    }

    final decoded = ZipDecoder().decodeBytes(duplicated);
    final listed = listZipMembers(InputMemoryStream(duplicated));

    expect(decoded.map((e) => e.name), ['a.json']);
    expect(listed.map((e) => e.name), ['a.json']);
    expect(listed.single.readBytes(), decoded.single.readBytes());
  });

  group('zipCentralDirectorySize', () {
    int archiveReads(Uint8List zip) =>
        (ZipDirectory()..read(InputMemoryStream(zip))).centralDirectorySize;

    test('matches what ZipDirectory reads', () {
      final plain = _zip({
        'a.txt': [1, 2, 3],
        'b.txt': List.filled(3000, 7),
      });
      // A ZIP stored inside a ZIP: its end record sits in member data, and
      // the search must still find the outer one, as ZipDirectory does.
      final nested = ZipEncoder().encodeBytes(
        Archive()..addFile(
          ArchiveFile.bytes('inner.zip', plain)
            ..compression = CompressionType.none,
        ),
      );
      final commented = ZipEncoder().encodeBytes(
        Archive()
          ..addFile(ArchiveFile.bytes('c.txt', [1]))
          ..comment = 'a comment',
      );
      for (final zip in [plain, nested, commented]) {
        expect(zipCentralDirectorySize(zip), archiveReads(zip));
        expect(zipCentralDirectorySize(zip), greaterThan(0));
      }
    });

    test('takes the ZIP64 record size where a locator precedes the end', () {
      final plain = _zip({
        'a.txt': [1, 2, 3],
      });
      final eocd = plain.length - 22;
      final real = ByteData.sublistView(
        plain,
      ).getUint32(eocd + 12, Endian.little);
      final cdOffset = ByteData.sublistView(
        plain,
      ).getUint32(eocd + 16, Endian.little);
      final record = ByteData(56)
        ..setUint32(0, 0x06064b50, Endian.little)
        ..setUint32(4, 44, Endian.little)
        ..setUint32(24, 1, Endian.little) // entries on this disk
        ..setUint32(32, 1, Endian.little) // entries
        ..setUint32(40, real, Endian.little) // directory size
        ..setUint32(48, cdOffset, Endian.little);
      final locator = ByteData(20)
        ..setUint32(0, 0x07064b50, Endian.little)
        ..setUint32(8, eocd, Endian.little)
        ..setUint32(16, 1, Endian.little);
      final end = Uint8List.fromList(plain.sublist(eocd));
      // The 32-bit size says "see ZIP64".
      ByteData.sublistView(end).setUint32(12, 0xFFFFFFFF, Endian.little);
      final zip64 = Uint8List.fromList([
        ...plain.sublist(0, eocd),
        ...record.buffer.asUint8List(),
        ...locator.buffer.asUint8List(),
        ...end,
      ]);

      expect(archiveReads(zip64), real);
      expect(zipCentralDirectorySize(zip64), real);
    });

    test('a 64-bit size past 32 bits saturates instead of wrapping', () {
      final plain = _zip({
        'a.txt': [1],
      });
      final eocd = plain.length - 22;
      final record = ByteData(56)
        ..setUint32(0, 0x06064b50, Endian.little)
        ..setUint32(44, 0x80000000, Endian.little); // high half of the size
      final locator = ByteData(20)
        ..setUint32(0, 0x07064b50, Endian.little)
        ..setUint32(8, eocd, Endian.little);
      final zip = Uint8List.fromList([
        ...plain.sublist(0, eocd),
        ...record.buffer.asUint8List(),
        ...locator.buffer.asUint8List(),
        ...plain.sublist(eocd),
      ]);

      expect(zipCentralDirectorySize(zip), greaterThan(1 << 40));
    });

    test('no end record reads as null; one pointing outside throws', () {
      expect(
        zipCentralDirectorySize(Uint8List.fromList('not a zip'.codeUnits)),
        isNull,
      );
      final plain = _zip({
        'a.txt': [1],
      });
      final eocd = plain.length - 22;
      final locator = ByteData(20)
        ..setUint32(0, 0x07064b50, Endian.little)
        ..setUint32(8, 0x7FFFFFFF, Endian.little);
      final zip = Uint8List.fromList([
        ...plain.sublist(0, eocd),
        ...locator.buffer.asUint8List(),
        ...plain.sublist(eocd),
      ]);
      expect(() => zipCentralDirectorySize(zip), throwsFormatException);
    });

    test('an end record past the reach of its comment is not looked for', () {
      final plain = _zip({
        'a.txt': [1],
      });
      // 70,000 bytes after the end record: further than any comment can
      // run, so the search stops short of it instead of scanning it all.
      final trailing = Uint8List.fromList([...plain, ...Uint8List(70000)]);
      expect(zipCentralDirectorySize(trailing), isNull);

      // Within reach, it is still the record ZipDirectory finds.
      final near = Uint8List.fromList([...plain, ...Uint8List(60000)]);
      expect(zipCentralDirectorySize(near), archiveReads(near));
    });
  });
}
