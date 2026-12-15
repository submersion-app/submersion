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
}
