import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/services/float16.dart';

import '../../../helpers/temp_dir.dart';
import '../domain/manifest_fixture.dart';

Uint8List _zipOf(String folder) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.bytes('$folder/Manifest.json', utf8.encode('{"model": 1}')),
    )
    ..addFile(ArchiveFile.bytes('$folder/Data/weights.bin', Uint8List(16)));
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

/// A people model zip that is not a zip at all.
final _brokenZip = Uint8List.fromList(List.generate(64, (i) => i));

final _peopleZip = _zipOf('detector-people.mlpackage');

/// A format 2 pack with one fish detector and, unless [people] is null, a
/// people detector whose Core ML model is [people], listed by its real
/// size and digest. [listed] overrides the listed digest.
SpeciesPackManifest _manifest(
  String version, {
  Uint8List? people,
  String? listed,
}) => SpeciesPackManifest.parse(
  manifestV2Json((m) {
    m['packVersion'] = version;
    (m['classifier']! as Map)['embeddingSize'] = 3;
    final detectors = m['detectors']! as List;
    detectors.removeAt(1);
    (m['files']! as List).removeWhere(
      (f) => (f as Map)['name'] == 'detector-megalodon.coreml.zip',
    );
    if (people != null) {
      m['peopleDetector'] = peopleDetectorBlock();
      (m['files']! as List).add({
        'name': 'detector-people.coreml.zip',
        'engine': 'coreml',
        'size': people.length,
        'sha256': listed ?? sha256.convert(people).toString(),
      });
    }
  }),
);

void main() {
  late Directory support;
  late SpeciesPackStore store;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('pack_store_people_test');
    store = SpeciesPackStore(
      supportPath: () async => support.path,
      engine: 'coreml',
    );
  });
  tearDown(() => deleteTempDir(support));

  /// Writes every file of [manifest] into staging, the people model as
  /// [people].
  Future<void> stage(SpeciesPackManifest manifest, {Uint8List? people}) async {
    final dir = await store.staging(manifest.packVersion);
    for (final detector in manifest.detectors) {
      File(
        p.join(
          dir.path,
          SpeciesPackManifest.modelFile(detector.file, 'coreml'),
        ),
      ).writeAsBytesSync(_zipOf('${detector.file}.mlpackage'));
    }
    if (people != null) {
      File(
        p.join(dir.path, 'detector-people.coreml.zip'),
      ).writeAsBytesSync(people);
    }
    File(
      p.join(dir.path, 'classifier.coreml.zip'),
    ).writeAsBytesSync(_zipOf('classifier.mlpackage'));
    File(p.join(dir.path, 'candidates.json')).writeAsStringSync(
      jsonEncode([
        {
          'gbifKey': 1,
          'scientificName': 'Scarus vetula',
          'commonName': 'Queen Parrotfish',
          'category': 'fish',
        },
      ]),
    );
    File(
      p.join(dir.path, 'text_embeddings.f16'),
    ).writeAsBytesSync(encodeFloat16(Float32List.fromList([0.1, 0.2, 0.3])));
    File(p.join(dir.path, 'regions.bin')).writeAsBytesSync(Uint8List(324));
  }

  /// What an older app leaves: the pack installed with the people model
  /// still zipped beside it, since it unpacks only the models it knows.
  Future<InstalledPack> installedByAnOlderApp(
    SpeciesPackManifest manifest,
    Uint8List zip,
  ) async {
    await stage(manifest, people: _peopleZip);
    final pack = await store.install(manifest);
    await Directory(
      p.join(pack.directory, 'detector-people'),
    ).delete(recursive: true);
    File(
      p.join(pack.directory, 'detector-people.coreml.zip'),
    ).writeAsBytesSync(zip);
    // A fresh store, as after the app updates.
    store = SpeciesPackStore(
      supportPath: () async => support.path,
      engine: 'coreml',
    );
    return pack;
  }

  group('the people detector (issue #5887)', () {
    test('install unpacks the people model and exposes its path', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      await stage(manifest, people: _peopleZip);

      final pack = await store.install(manifest);

      expect(p.basename(pack.peopleDetectorPath!), 'detector-people.mlpackage');
      expect(
        p.isWithin(
          p.join(pack.directory, 'detector-people'),
          pack.peopleDetectorPath!,
        ),
        isTrue,
      );
      expect(
        File(p.join(pack.directory, 'detector-people.coreml.zip')).existsSync(),
        isFalse,
      );
      expect(await store.installed(), pack);
    });

    test('a pack without the block installs as before', () async {
      final manifest = _manifest('2026.12.1');
      await stage(manifest);

      final pack = await store.install(manifest);

      expect(pack.peopleDetectorPath, isNull);
      expect(pack.detectorPaths, hasLength(1));
    });

    test(
      'a people zip that will not unpack leaves the pack installed',
      () async {
        final manifest = _manifest('2026.12.1', people: _brokenZip);
        await stage(manifest, people: _brokenZip);

        final pack = await store.install(manifest);

        expect(pack.peopleDetectorPath, isNull);
        expect(pack.detectorPaths, hasLength(1));
        expect(
          Directory(p.join(pack.directory, 'detector-people')).existsSync(),
          isFalse,
        );
      },
    );

    test('a pack installed by an older app is repaired on read', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      await installedByAnOlderApp(manifest, _peopleZip);

      final pack = await store.installed();

      expect(
        p.basename(pack!.peopleDetectorPath!),
        'detector-people.mlpackage',
      );
      expect(
        File(p.join(pack.directory, 'detector-people.coreml.zip')).existsSync(),
        isFalse,
      );
    });

    test(
      'a leftover zip that does not match the manifest is not unpacked',
      () async {
        final manifest = _manifest(
          '2026.12.1',
          people: _peopleZip,
          listed: 'b' * 64,
        );
        await installedByAnOlderApp(manifest, _peopleZip);

        final pack = await store.installed();

        expect(pack, isNotNull);
        expect(pack!.peopleDetectorPath, isNull);
        expect(pack.detectorPaths, hasLength(1));
        expect(
          Directory(p.join(pack.directory, 'detector-people')).existsSync(),
          isFalse,
        );
      },
    );

    test('two reads while repairing unpack once', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      await installedByAnOlderApp(manifest, _peopleZip);

      final packs = await Future.wait([store.installed(), store.installed()]);

      expect(packs[0]!.peopleDetectorPath, isNotNull);
      expect(packs[1]!.peopleDetectorPath, packs[0]!.peopleDetectorPath);
    });

    test('a repair that fails is not tried again in this store', () async {
      final manifest = _manifest('2026.12.1', people: _brokenZip);
      await installedByAnOlderApp(manifest, _brokenZip);

      final first = await store.installed();
      // A second read finds the zip still there and must not try it again.
      final second = await store.installed();

      expect(first!.peopleDetectorPath, isNull);
      expect(second!.peopleDetectorPath, isNull);
      expect(second.detectorPaths, hasLength(1));
    });

    test('adoptManifest keeps the people path while the block stays', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      await stage(manifest, people: _peopleZip);
      final pack = await store.install(manifest);

      final adopted = await store.adoptManifest(pack, manifest);

      expect(adopted.peopleDetectorPath, pack.peopleDetectorPath);
    });

    test('adoptManifest drops the people path with the block', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      await stage(manifest, people: _peopleZip);
      final pack = await store.install(manifest);

      final adopted = await store.adoptManifest(pack, _manifest('2026.12.1'));

      expect(adopted.peopleDetectorPath, isNull);
    });
  });
}
