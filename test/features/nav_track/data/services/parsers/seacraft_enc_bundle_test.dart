import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, bytes) => archive.add(ArchiveFile.bytes(name, bytes)));
  return ZipEncoder().encodeBytes(archive);
}

/// Where [part] first starts in [whole], or -1.
int _indexOf(List<int> whole, List<int> part) {
  for (var i = 0; i + part.length <= whole.length; i++) {
    var j = 0;
    while (j < part.length && whole[i + j] == part[j]) {
      j++;
    }
    if (j == part.length) return i;
  }
  return -1;
}

/// [zip] with every member marked a Unix symbolic link in the central
/// directory. The ZIP decoder inflates a link's target as soon as it lists
/// the archive, with no cap; these targets are not UTF-8, so a check that
/// lets it fails on them.
Uint8List _asSymlinks(Uint8List zip) {
  final out = Uint8List.fromList(zip);
  final data = ByteData.sublistView(out);
  for (var i = 0; i + 46 <= out.length; i++) {
    if (data.getUint32(i, Endian.little) != 0x02014b50) continue;
    out[i + 5] = 3; // made by: Unix
    data.setUint32(i + 38, 0xA1FF << 16, Endian.little); // mode: link
  }
  return out;
}

void main() {
  final dat = Uint8List.fromList(List.generate(72, (i) => i));
  final loc = Uint8List.fromList(List.generate(16, (i) => 200 - i));
  final settings = Uint8List.fromList(latin1.encode('MODE:M-P\r\n'));

  test('keeps every file byte for byte through encode and read', () {
    final bytes = SeacraftEncBundle(
      routeNumber: '013',
      dat: dat,
      loc: loc,
      settings: settings,
      utcOffsetMinutes: 120,
    ).encode();

    expect(isSeacraftEncBundleBytes(bytes), isTrue);
    final read = readSeacraftEncBundle(bytes);
    expect(read.routeNumber, '013');
    expect(read.dat, dat);
    expect(read.loc, loc);
    expect(read.settings, settings);
    expect(read.utcOffsetMinutes, 120);
  });

  test('stores the files under the console names', () {
    final bytes = SeacraftEncBundle(routeNumber: '007', dat: dat).encode();
    final names = ZipDecoder().decodeBytes(bytes).map((f) => f.name).toSet();
    expect(names, {'007.DAT', kSeacraftEncManifestName});
  });

  test('reads a ZIP made by hand, in a folder, any case', () {
    final read = readSeacraftEncBundle(
      _zip({
        'route/005.dat': dat,
        'route/005.loc': loc,
        'route/notes.txt': [1, 2],
        '__MACOSX/._005.dat': [0],
      }),
    );
    expect(read.routeNumber, '005');
    expect(read.dat, dat);
    expect(read.loc, loc);
    expect(read.settings, isNull);
    expect(read.utcOffsetMinutes, isNull);
  });

  test('rejects an archive without a recording', () {
    expect(
      () => readSeacraftEncBundle(_zip({'005.LOC': loc})),
      throwsA(isA<SeacraftEncBundleException>()),
    );
  });

  test('rejects an archive with two recordings', () {
    expect(
      () => readSeacraftEncBundle(_zip({'005.DAT': dat, '006.DAT': dat})),
      throwsA(isA<SeacraftEncBundleException>()),
    );
  });

  test('rejects a member over its cap', () {
    expect(
      () => readSeacraftEncBundle(
        _zip({'005.DAT': dat, '005.T': Uint8List(64 * 1024 + 1)}),
      ),
      throwsA(isA<SeacraftEncBundleException>()),
    );
  });

  test(
    'rejects a member that claims to be small and inflates past its cap',
    () {
      // 2 MiB of zeros deflates to a few kilobytes; both headers then claim
      // the file is 72 bytes, so only the inflated length can catch it.
      final zip = _zip({'005.DAT': Uint8List(2 * 1024 * 1024)});
      final data = ByteData.sublistView(zip);
      for (var o = 0; o + 4 <= zip.length; o++) {
        final signature = data.getUint32(o, Endian.little);
        if (signature == 0x04034b50) data.setUint32(o + 22, 72, Endian.little);
        if (signature == 0x02014b50) data.setUint32(o + 24, 72, Endian.little);
      }

      expect(
        () => readSeacraftEncBundle(zip),
        throwsA(
          isA<SeacraftEncBundleException>().having(
            (e) => e.message,
            'message',
            contains('larger than'),
          ),
        ),
      );
    },
  );

  test('rejects a member whose bytes do not match its checksum', () {
    final archive = Archive()
      ..add(
        ArchiveFile.bytes('013.DAT', dat)..compression = CompressionType.none,
      );
    final zip = ZipEncoder().encodeBytes(archive);
    // Stored, the recording sits in the archive as it is: damage one byte.
    final at = _indexOf(zip, dat);
    expect(at, greaterThan(0));
    zip[at + 10] ^= 0xFF;
    expect(
      () => readSeacraftEncBundle(zip),
      throwsA(isA<SeacraftEncBundleException>()),
    );
  });

  test('rejects bytes that are not a ZIP', () {
    final bytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3]);
    expect(
      () => readSeacraftEncBundle(bytes),
      throwsA(isA<SeacraftEncBundleException>()),
    );
  });

  int? offsetOf(String value) => readSeacraftEncBundle(
    _zip({
      '005.DAT': dat,
      kSeacraftEncManifestName: utf8.encode('{"utcOffsetMinutes": $value}'),
    }),
  ).utcOffsetMinutes;

  test('ignores a manifest offset that cannot be a time zone', () {
    expect(offsetOf('99999'), isNull);
    // Real zones run from UTC-12 to UTC+14: a day off is no zone.
    expect(offsetOf('1440'), isNull);
    expect(offsetOf('-1440'), isNull);
    expect(offsetOf('855'), isNull);
    expect(offsetOf('-735'), isNull);
  });

  test('keeps a manifest offset at the edges of the real zones', () {
    expect(offsetOf('840'), 840);
    expect(offsetOf('-720'), -720);
  });

  test('a CSV is not a bundle', () {
    expect(
      isSeacraftEncBundleBytes(Uint8List.fromList(utf8.encode('Time,X'))),
      isFalse,
    );
  });

  group('isSeacraftEncBundleMembers', () {
    test('takes one recording with its own files, in any folder', () {
      expect(isSeacraftEncBundleMembers(['013.DAT']), isTrue);
      expect(
        isSeacraftEncBundleMembers([
          'Route 13/013.DAT',
          'Route 13/013.loc',
          'Route 13/013.T',
          kSeacraftEncManifestName,
          '__MACOSX/Route 13/._013.DAT',
          'Route 13/.DS_Store',
        ]),
        isTrue,
      );
    });

    test('takes the route folder with its CSV export, and ./ paths', () {
      expect(
        isSeacraftEncBundleMembers([
          '013.DAT',
          '013.LOC',
          'Route 2026.11.03 013.DAT.csv',
        ]),
        isTrue,
      );
      expect(isSeacraftEncBundleMembers(['./013.DAT', './013.T']), isTrue);
      // Another route's CSV is another route.
      expect(
        isSeacraftEncBundleMembers(['013.DAT', 'Route 014.DAT.csv']),
        isFalse,
      );
      expect(isSeacraftEncBundleMembers(['Route 013.DAT.csv']), isFalse);
    });

    test('turns away an archive of anything else', () {
      // Someone's dive logs with a recording among them.
      expect(isSeacraftEncBundleMembers(['013.DAT', 'dive.uddf']), isFalse);
      expect(isSeacraftEncBundleMembers(['013.DAT', '014.DAT']), isFalse);
      expect(isSeacraftEncBundleMembers(['013.DAT', '014.LOC']), isFalse);
      expect(isSeacraftEncBundleMembers(['013.LOC', '013.T']), isFalse);
      expect(isSeacraftEncBundleMembers(const []), isFalse);
    });

    test('isSeacraftEncBundleOnly reads the names from the bytes', () {
      expect(isSeacraftEncBundleOnly(_zip({'013.DAT': dat})), isTrue);
      expect(
        isSeacraftEncBundleOnly(
          _zip({
            '013.DAT': dat,
            'dive.uddf': [1],
          }),
        ),
        isFalse,
      );
      expect(isSeacraftEncBundleOnly(dat), isFalse);
    });

    test('lists a ZIP without inflating any member', () {
      final zip = _asSymlinks(_zip({'013.DAT': List<int>.filled(36, 0xFF)}));
      expect(isSeacraftEncBundleOnly(zip), isTrue);
      expect(readSeacraftEncBundle(zip).dat, List<int>.filled(36, 0xFF));
    });
  });

  group('seacraftEncBundleRouteNumber', () {
    test('reads the route from the ZIP directory, under any name', () {
      final bundle = SeacraftEncBundle(
        routeNumber: '013',
        dat: Uint8List(72),
      ).encode();
      expect(seacraftEncBundleRouteNumber(bundle), '013');
      expect(
        seacraftEncBundleRouteNumber(
          _zip({
            'trip/014.dat': List<int>.filled(36, 0),
            'trip/014.T': utf8.encode('MODE:M-P'),
          }),
        ),
        '014',
      );
    });

    test('is null without exactly one recording or a readable ZIP', () {
      expect(
        seacraftEncBundleRouteNumber(
          _zip({
            '013.DAT': List<int>.filled(36, 0),
            '014.DAT': List<int>.filled(36, 0),
          }),
        ),
        isNull,
      );
      expect(
        seacraftEncBundleRouteNumber(_zip({'013.T': utf8.encode('MODE')})),
        isNull,
      );
      expect(
        seacraftEncBundleRouteNumber(
          Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3]),
        ),
        isNull,
      );
    });
  });
}
