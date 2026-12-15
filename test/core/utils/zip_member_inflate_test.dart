import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/zip_listing.dart';
import 'package:submersion/core/utils/zip_member_inflate.dart';

ArchiveFile _member(List<int> data, {CompressionType? compression}) {
  final entry = ArchiveFile.bytes('m.bin', data);
  if (compression != null) entry.compression = compression;
  final zip = ZipEncoder().encodeBytes(Archive()..addFile(entry));
  return listZipMembers(InputMemoryStream(zip)).single;
}

/// A one-member ZIP of [data] with [patch] applied to its bytes, listed.
/// The local header sits at offset 0: flags at 6, method at 8, and the
/// member's data after its 30 fixed bytes and its name.
ArchiveFile _patched(List<int> data, void Function(Uint8List zip) patch) {
  final zip = Uint8List.fromList(
    ZipEncoder().encodeBytes(
      Archive()..addFile(ArchiveFile.bytes('m.bin', data)),
    ),
  );
  patch(zip);
  return listZipMembers(InputMemoryStream(zip)).single;
}

void main() {
  final text = Uint8List.fromList(List.generate(5000, (i) => 65 + i % 26));

  test('reads a deflated member and a stored one', () {
    expect(inflateZipMember(_member(text), maxBytes: 5000), text);
    expect(
      inflateZipMember(
        _member(text, compression: CompressionType.none),
        maxBytes: 5000,
      ),
      text,
    );
  });

  test('refuses either kind past the cap, with its message', () {
    for (final compression in [null, CompressionType.none]) {
      expect(
        () => inflateZipMember(
          _member(text, compression: compression),
          maxBytes: 4999,
          message: 'too big',
        ),
        throwsA(
          isA<OutputLimitExceeded>().having(
            (e) => e.message,
            'message',
            'too big',
          ),
        ),
      );
    }
  });

  test('the cap holds whatever size the archive declares', () {
    // 8 MiB of zeros deflates to a few KB; the cap stops it at 64 KiB.
    final bomb = _member(Uint8List(8 * 1024 * 1024));
    expect(
      () => inflateZipMember(bomb, maxBytes: 64 * 1024),
      throwsA(isA<OutputLimitExceeded>()),
    );
  });

  test('an oversize refusal is still a FormatException', () {
    expect(
      () => inflateZipMember(_member(text), maxBytes: 10),
      throwsFormatException,
    );
  });

  test('a member that is not from a ZIP is refused', () {
    expect(
      () => inflateZipMember(ArchiveFile.bytes('x', text), maxBytes: 5000),
      throwsFormatException,
    );
  });

  test('an empty member reads as empty, stored or deflated', () {
    for (final compression in [null, CompressionType.none]) {
      expect(
        inflateZipMember(_member([], compression: compression), maxBytes: 0),
        isEmpty,
      );
    }
  });

  test('a member read twice gives the same bytes', () {
    final member = _member(text);
    expect(inflateZipMember(member, maxBytes: 5000), text);
    expect(inflateZipMember(member, maxBytes: 5000), text);
  });

  test('an encrypted member is refused', () {
    final member = _patched(text, (zip) => zip[6] |= 0x1);
    expect(
      () => inflateZipMember(member, maxBytes: 5000),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('encrypted'),
        ),
      ),
    );
  });

  test('a bzip2 member is refused', () {
    final member = _patched(text, (zip) => zip[8] = 12);
    expect(
      () => inflateZipMember(member, maxBytes: 5000),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('bzip2'),
        ),
      ),
    );
  });

  test('a member with corrupt deflate data is refused', () {
    // First block marked final with the reserved block type.
    final member = _patched(text, (zip) => zip[30 + 'm.bin'.length] = 0xFF);
    expect(
      () => inflateZipMember(member, maxBytes: 5000),
      throwsA(
        isA<FormatException>()
            .having((e) => e, 'type', isNot(isA<OutputLimitExceeded>()))
            .having((e) => e.message, 'message', contains('corrupt')),
      ),
    );
  });
}
