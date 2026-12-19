import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/training/domain/signal_catalogue.dart';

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
  test('catalogue lists 25 entries in group order with unique ids', () {
    expect(kSignalCatalogue, hasLength(25));
    expect(kSignalCatalogue.map((e) => e.id).toSet(), hasLength(25));
    final order = kSignalCatalogue.map((e) => e.group.index).toList();
    expect(order, [...order]..sort());
    expect(signalsIn(SignalGroup.surface).map((e) => e.id), [
      'surface_ok_head',
      'surface_ok_arms',
      'surface_distress',
    ]);
    expect(signalsIn(SignalGroup.light).map((e) => e.id), [
      'light_ok',
      'light_attention',
      'light_emergency',
    ]);
  });

  test('every group has at least one entry', () {
    for (final group in SignalGroup.values) {
      expect(signalsIn(group), isNotEmpty, reason: group.name);
    }
  });

  test('every entry has a square PNG that is registered', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/signals/'));
    for (final e in kSignalCatalogue) {
      expect(e.assetPath, 'assets/signals/${e.id}.png');
      final file = File(p.joinAll(e.assetPath.split('/')));
      expect(file.existsSync(), isTrue, reason: e.id);
      final size = _pngSize(file.readAsBytesSync());
      expect(size, isNotNull, reason: '${e.id} is not a PNG');
      expect(size!.width, size.height, reason: '${e.id} must be square');
      expect(size.width, greaterThanOrEqualTo(400), reason: e.id);
    }
  });

  test('assets/signals holds no file the catalogue does not name', () {
    final names = kSignalCatalogue.map((e) => '${e.id}.png').toSet();
    final files = Directory(
      p.join('assets', 'signals'),
    ).listSync().map((f) => p.basename(f.path)).toSet();
    expect(files, names);
  });

  test('the credits file names every illustration', () {
    final credits = File(
      p.join('assets', 'licenses', 'signal_illustrations.txt'),
    ).readAsStringSync();
    expect(credits, contains('CC BY-SA 3.0'));
    for (final e in kSignalCatalogue) {
      expect(credits, contains('${e.id}.png'), reason: e.id);
    }
  });
}
