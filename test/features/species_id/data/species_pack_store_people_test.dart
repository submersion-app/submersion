import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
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

/// A people model zip whose one entry would land outside its folder.
Uint8List get _escapingZip {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes('../escaped.bin', Uint8List(16)));
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

final _peopleZip = _zipOf('detector-people.mlpackage');

/// Holds the first check of whether [path] exists until [release], so a
/// read can be stopped between taking the pack and looking for its zip.
final class _HoldFirstExists extends IOOverrides {
  _HoldFirstExists(this.path);

  final String path;

  /// Completes when the check is reached.
  final reached = Completer<void>();
  final release = Completer<void>();

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path == this.path ? _HeldFile(file, this) : file;
  }
}

class _HeldFile implements File {
  _HeldFile(this._file, this._hold);

  final File _file;
  final _HoldFirstExists _hold;

  @override
  String get path => _file.path;

  @override
  Future<bool> exists() async {
    if (!_hold.reached.isCompleted) {
      _hold.reached.complete();
      await _hold.release.future;
    }
    return _file.exists();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// A store whose first manifest adoption waits for [gate]: a diver model
/// take is held there, its old model already set aside.
class _GatedAdoption extends SpeciesPackStore {
  _GatedAdoption(String support)
    : super(supportPath: () async => support, engine: 'coreml');

  Completer<void>? gate;

  /// Completes when the held adoption is reached.
  final reached = Completer<void>();

  @override
  Future<InstalledPack> adoptManifest(
    InstalledPack pack,
    SpeciesPackManifest manifest, {
    File? names,
  }) async {
    final held = gate;
    gate = null;
    if (held != null) {
      reached.complete();
      await held.future;
    }
    return super.adoptManifest(pack, manifest, names: names);
  }
}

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
  late List<String> unpacked;
  late List<String> logged;

  /// A store whose unpacking is counted, by the folder it unpacks into.
  SpeciesPackStore newStore() => SpeciesPackStore(
    supportPath: () async => support.path,
    engine: 'coreml',
    unpack: (zipPath, outPath) async {
      unpacked.add(p.basename(outPath));
      unpackModelZip(zipPath, outPath);
    },
  );

  setUp(() async {
    support = await Directory.systemTemp.createTemp('pack_store_people_test');
    unpacked = [];
    logged = [];
    store = newStore();
    final sub = LoggerService.logStream.listen((LogEntry entry) {
      if (entry.message.contains('people')) logged.add(entry.message);
    });
    addTearDown(sub.cancel);
  });
  tearDown(() => deleteTempDir(support));

  /// Unpackings of the people model, wherever they went.
  int peopleUnpacks() =>
      unpacked.where((f) => f.startsWith('detector-people')).length;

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
    store = newStore();
    unpacked.clear();
    return pack;
  }

  group('taking the diver model in place (issue #5887)', () {
    Uint8List anotherModel() {
      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'detector-people.mlpackage/Manifest.json',
            utf8.encode('{"model": 2}'),
          ),
        );
      return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
    }

    Future<InstalledPack> installedWithout() async {
      final manifest = _manifest('2026.12.1');
      await stage(manifest);
      return store.install(manifest);
    }

    Future<File> downloaded(
      InstalledPack pack,
      SpeciesPackManifest manifest,
      Uint8List bytes,
    ) async {
      final file = File(store.peopleModelDownloadPath(pack, manifest));
      await file.writeAsBytes(bytes);
      return file;
    }

    test('a verified download is unpacked and the manifest taken', () async {
      final pack = await installedWithout();
      final offered = _manifest('2026.12.1', people: _peopleZip);

      final taken = await store.adoptPeopleModel(
        pack,
        offered,
        await downloaded(pack, offered, _peopleZip),
      );

      expect(taken.peopleDetectorPath, isNotNull);
      expect(taken.manifest.peopleDetector, isNotNull);
      expect((await store.installed())!.peopleDetectorPath, isNotNull);
      expect(
        File(p.join(pack.directory, 'detector-people.coreml.zip')).existsSync(),
        isFalse,
      );
    });

    test('a download that is not the model listed is refused and the old '
        'manifest kept', () async {
      final pack = await installedWithout();
      final offered = _manifest('2026.12.1', people: _peopleZip);

      await expectLater(
        store.adoptPeopleModel(
          pack,
          offered,
          await downloaded(pack, offered, anotherModel()),
        ),
        throwsA(isA<PackManifestException>()),
      );

      final now = (await store.installed())!;
      expect(now.manifest.peopleDetector, isNull);
      expect(now.peopleDetectorPath, isNull);
    });

    test('a model that will not unpack is reported, its zip kept', () async {
      final pack = await installedWithout();
      // Listed as these bytes, so it checks out, but it is no zip.
      final notAZip = Uint8List.fromList(List.filled(64, 7));
      final offered = _manifest('2026.12.1', people: notAZip);

      await expectLater(
        store.adoptPeopleModel(
          pack,
          offered,
          await downloaded(pack, offered, notAZip),
        ),
        throwsA(isA<FileSystemException>()),
      );

      final now = (await store.installed())!;
      expect(now.peopleDetectorPath, isNull);
      // The pack keeps the manifest it had: nothing advertises a model it
      // cannot load, and no other change of the republish is taken.
      expect(now.manifest, pack.manifest);
      // The zip waits where a download leaves it, for the next try, never
      // under the model's own name, where it would shadow the pack's model.
      expect(
        File(p.join(pack.directory, 'detector-people.coreml.zip')).existsSync(),
        isFalse,
      );
      expect(store.peopleModelInPack(now, offered)?.path, isNotNull);
    });

    test(
      'a newer model that will not unpack leaves the model the pack had',
      () async {
        final first = _manifest('2026.12.1', people: _peopleZip);
        await stage(first, people: _peopleZip);
        final pack = await store.install(first);
        final working = pack.peopleDetectorPath;
        expect(working, isNotNull);
        final notAZip = Uint8List.fromList(List.filled(64, 7));
        final offered = _manifest('2026.12.1', people: notAZip);

        await expectLater(
          store.adoptPeopleModel(
            pack,
            offered,
            await downloaded(pack, offered, notAZip),
          ),
          throwsA(isA<FileSystemException>()),
        );

        final now = (await newStore().installed())!;
        expect(now.manifest, pack.manifest);
        expect(now.peopleDetectorPath, working);
        expect(
          File(working!).existsSync() || Directory(working).existsSync(),
          isTrue,
        );
      },
    );

    test(
      'a newer model taken replaces the old one, leaving nothing aside',
      () async {
        final first = _manifest('2026.12.1', people: _peopleZip);
        await stage(first, people: _peopleZip);
        final pack = await store.install(first);
        final offered = _manifest('2026.12.1', people: anotherModel());

        final taken = await store.adoptPeopleModel(
          pack,
          offered,
          await downloaded(pack, offered, anotherModel()),
        );

        expect(taken.peopleDetectorPath, isNotNull);
        expect(taken.manifest, offered);
        expect(
          Directory(
            p.join(pack.directory, 'detector-people.kept'),
          ).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'a model a take cut short set aside goes when the pack is next read',
      () async {
        final first = _manifest('2026.12.1', people: _peopleZip);
        await stage(first, people: _peopleZip);
        final pack = await store.install(first);
        // The app stopped mid-take, after a model was set aside.
        final aside = Directory(p.join(pack.directory, 'detector-people.kept'))
          ..createSync();
        File(p.join(aside.path, 'weights.bin')).writeAsBytesSync(Uint8List(16));

        final now = (await newStore().installed())!;

        expect(aside.existsSync(), isFalse);
        expect(now.peopleDetectorPath, pack.peopleDetectorPath);
      },
    );

    test(
      'a take clears what a take cut short set aside, though no model is home',
      () async {
        final first = _manifest('2026.12.1', people: _peopleZip);
        await stage(first, people: _peopleZip);
        final pack = await store.install(first);
        // Stopped right after the model was set aside: none is home.
        Directory(
          p.join(pack.directory, 'detector-people'),
        ).renameSync(p.join(pack.directory, 'detector-people.kept'));
        final offered = _manifest('2026.12.1', people: anotherModel());

        final taken = await store.adoptPeopleModel(
          pack,
          offered,
          await downloaded(pack, offered, anotherModel()),
        );

        expect(taken.peopleDetectorPath, isNotNull);
        expect(
          Directory(
            p.join(pack.directory, 'detector-people.kept'),
          ).existsSync(),
          isFalse,
        );
      },
    );

    test('a read while a take runs leaves the model it set aside', () async {
      final first = _manifest('2026.12.1', people: _peopleZip);
      await stage(first, people: _peopleZip);
      final pack = await store.install(first);
      final gate = Completer<void>();
      final taking = _GatedAdoption(support.path)..gate = gate;
      final offered = _manifest('2026.12.1', people: anotherModel());

      final take = taking.adoptPeopleModel(
        pack,
        offered,
        await downloaded(pack, offered, anotherModel()),
      );
      await taking.reached.future;
      final aside = Directory(p.join(pack.directory, 'detector-people.kept'));
      expect(aside.existsSync(), isTrue);
      await taking.installed();

      // A failed take would put it back: a read must not take it away.
      expect(aside.existsSync(), isTrue);
      gate.complete();
      await take;
      expect(aside.existsSync(), isFalse);
    });

    test('a partial download is no zip to take again', () async {
      final pack = await installedWithout();
      final offered = _manifest('2026.12.1', people: _peopleZip);
      await downloaded(pack, offered, _peopleZip.sublist(0, 10));

      expect(store.peopleModelInPack(pack, offered), isNull);
    });

    test('a partial download never counts as the pack\'s model', () async {
      final pack = await installedWithout();
      final offered = _manifest('2026.12.1', people: _peopleZip);
      await store.adoptManifest(pack, offered);
      await downloaded(pack, offered, _peopleZip.sublist(0, 10));

      expect((await store.installed())!.peopleDetectorPath, isNull);
    });

    test('a manifest whose people model changed drops the old model', () async {
      final first = _manifest('2026.12.1', people: _peopleZip);
      await stage(first, people: _peopleZip);
      final pack = await store.install(first);
      expect(pack.peopleDetectorPath, isNotNull);
      final changed = _manifest('2026.12.1', people: anotherModel());

      final adopted = await store.adoptManifest(pack, changed);

      expect(adopted.peopleDetectorPath, isNull);
      expect((await newStore().installed())!.peopleDetectorPath, isNull);
    });

    test('a manifest with the same people model keeps it', () async {
      final first = _manifest('2026.12.1', people: _peopleZip);
      await stage(first, people: _peopleZip);
      final pack = await store.install(first);

      final adopted = await store.adoptManifest(pack, first);

      expect(adopted.peopleDetectorPath, pack.peopleDetectorPath);
    });
  });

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

    for (final (name, zip) in [
      ('holds no model', _brokenZip),
      ('would land outside its folder', _escapingZip),
    ]) {
      test('a people zip that $name leaves the pack installed', () async {
        final manifest = _manifest('2026.12.1', people: zip);
        await stage(manifest, people: zip);

        final pack = await store.install(manifest);
        await pumpEventQueue();

        expect(pack.peopleDetectorPath, isNull);
        expect(pack.detectorPaths, hasLength(1));
        expect(
          Directory(p.join(pack.directory, 'detector-people')).existsSync(),
          isFalse,
        );
        expect(logged, hasLength(1));
      });
    }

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
      expect(peopleUnpacks(), 1);
    });

    test('a read that finds the zip gone after another read repaired the '
        'pack gives the repaired model', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      final old = await installedByAnOlderApp(manifest, _peopleZip);
      final hold = _HoldFirstExists(
        p.join(old.directory, 'detector-people.coreml.zip'),
      );

      // This read takes the pack before any repair, then waits at the zip.
      final first = IOOverrides.runWithIOOverrides(store.installed, hold);
      await hold.reached.future;
      final repaired = await store.installed();
      hold.release.complete();

      expect(repaired!.peopleDetectorPath, isNotNull);
      expect((await first)!.peopleDetectorPath, repaired.peopleDetectorPath);
      expect(peopleUnpacks(), 1);
    });

    for (final (name, zip) in [
      ('holds no model', _brokenZip),
      ('would land outside its folder', _escapingZip),
    ]) {
      test('a repair whose zip $name is logged, left, and not tried again '
          'in this store', () async {
        final manifest = _manifest('2026.12.1', people: zip);
        final pack = await installedByAnOlderApp(manifest, zip);

        final first = await store.installed();
        final second = await store.installed();
        await pumpEventQueue();

        expect(first!.peopleDetectorPath, isNull);
        expect(second!.peopleDetectorPath, isNull);
        expect(second.detectorPaths, hasLength(1));
        expect(peopleUnpacks(), 1);
        expect(logged, hasLength(1));
        expect(
          File(
            p.join(pack.directory, 'detector-people.coreml.zip'),
          ).existsSync(),
          isTrue,
        );
        expect(
          Directory(p.join(pack.directory, 'detector-people')).existsSync(),
          isFalse,
        );
      });
    }

    test('a repair cut short is done again at the next launch', () async {
      final manifest = _manifest('2026.12.1', people: _peopleZip);
      final pack = await installedByAnOlderApp(manifest, _peopleZip);
      // What a repair killed partway leaves: part of the model where the
      // model goes, and the zip, removed only after a good unpack.
      final partial = Directory(p.join(pack.directory, 'detector-people'))
        ..createSync();
      File(p.join(partial.path, 'half.bin')).writeAsBytesSync(Uint8List(4));

      final repaired = await store.installed();

      expect(
        p.basename(repaired!.peopleDetectorPath!),
        'detector-people.mlpackage',
      );
      expect(File(p.join(partial.path, 'half.bin')).existsSync(), isFalse);
      expect(
        File(p.join(pack.directory, 'detector-people.coreml.zip')).existsSync(),
        isFalse,
      );
    });

    for (final (name, listed) in [
      ('is not the one listed', 'b' * 64),
      ('will not unpack', null),
    ]) {
      test('a model folder is not used while a leftover zip that $name '
          'remains', () async {
        final zip = listed == null ? _brokenZip : _peopleZip;
        final manifest = _manifest('2026.12.1', people: zip, listed: listed);
        final pack = await installedByAnOlderApp(manifest, zip);
        // A folder the zip has not verified: left by a repair cut short.
        final stale = Directory(p.join(pack.directory, 'detector-people'))
          ..createSync();
        File(p.join(stale.path, 'half.bin')).writeAsBytesSync(Uint8List(4));

        final first = await store.installed();
        final second = await store.installed();

        expect(first!.peopleDetectorPath, isNull);
        expect(second!.peopleDetectorPath, isNull);
        expect(second.detectorPaths, hasLength(1));
      });
    }

    test('a block this build cannot read is logged once per store', () async {
      final manifest = SpeciesPackManifest.parse(
        manifestV2Json((m) {
          m['packVersion'] = '2026.12.1';
          (m['classifier']! as Map)['embeddingSize'] = 3;
          (m['detectors']! as List).removeAt(1);
          (m['files']! as List).removeWhere(
            (f) => (f as Map)['name'] == 'detector-megalodon.coreml.zip',
          );
          m['peopleDetector'] = {...peopleDetectorBlock(), 'format': 'yolo'};
        }),
      );
      await stage(manifest);
      await store.install(manifest);

      await store.installed();
      await store.installed();
      await pumpEventQueue();

      expect(logged, hasLength(1));
      expect(logged.single, contains('yolo'));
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
