import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/training/domain/flag_catalogue.dart';

/// The PNG signature, then the IHDR chunk's width and height (big endian).
({int width, int height})? _pngSize(Uint8List bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length < 24) return null;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[i] != signature[i]) return null;
  }
  final data = ByteData.sublistView(bytes);
  return (width: data.getUint32(16), height: data.getUint32(20));
}

void main() {
  test('catalogue lists 14 entries in group order with unique ids', () {
    expect(kFlagCatalogue, hasLength(14));
    expect(kFlagCatalogue.map((e) => e.id).toSet(), hasLength(14));
    final order = kFlagCatalogue.map((e) => e.group.index).toList();
    expect(order, [...order]..sort());
    expect(flagsIn(FlagGroup.diveFlags).map((e) => e.id), [
      'alpha',
      'diver_down',
    ]);
    expect(flagsIn(FlagGroup.boatSignals).map((e) => e.id), [
      'day_shape',
      'night_lights',
    ]);
    expect(flagsIn(FlagGroup.codeFlags).map((e) => e.id), [
      'oscar',
      'victor',
      'whiskey',
      'november_charlie',
    ]);
    expect(flagsIn(FlagGroup.beachFlags).map((e) => e.id), [
      'beach_red_yellow',
      'beach_red',
      'beach_double_red',
      'beach_yellow',
      'beach_chequered',
      'beach_purple',
    ]);
  });

  test('regional is exactly diver_down and the six beach flags', () {
    expect(kFlagCatalogue.where((e) => e.regional).map((e) => e.id).toSet(), {
      'diver_down',
      ...flagsIn(FlagGroup.beachFlags).map((e) => e.id),
    });
  });

  test('seenAtNight is exactly night_lights', () {
    expect(kFlagCatalogue.where((e) => e.seenAtNight).map((e) => e.id), [
      'night_lights',
    ]);
  });

  test('every entry has a registered PNG at least 300 px on its long side', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/flags/'));
    for (final e in kFlagCatalogue) {
      expect(e.assetPath, 'assets/flags/${e.id}.png');
      final file = File(p.joinAll(e.assetPath.split('/')));
      expect(file.existsSync(), isTrue, reason: e.id);
      final size = _pngSize(file.readAsBytesSync());
      expect(size, isNotNull, reason: '${e.id} is not a PNG');
      expect(
        math.max(size!.width, size.height),
        greaterThanOrEqualTo(300),
        reason: e.id,
      );
    }
  });

  test('assets/flags holds no file the catalogue does not name', () {
    final names = kFlagCatalogue.map((e) => '${e.id}.png').toSet();
    final files = Directory(
      p.join('assets', 'flags'),
    ).listSync().map((f) => p.basename(f.path)).toSet();
    expect(files, names);
  });

  test('the credits file names every picture', () {
    final credits = File(
      p.join('assets', 'licenses', 'flag_illustrations.txt'),
    ).readAsStringSync();
    for (final e in kFlagCatalogue) {
      expect(credits, contains('${e.id}.png'), reason: e.id);
    }
  });
}
