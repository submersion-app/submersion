import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';
import 'package:submersion/features/species_id/presentation/providers/pack_names_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';

import '../../../helpers/temp_dir.dart';
import '../data/fake_vision_engine.dart';
import '../domain/manifest_fixture.dart';
import 'species_id_fakes.dart';

class _Client extends SpeciesPackManifestClient {
  _Client() : super(url: Uri.parse('https://example.test/pack/manifest.json'));

  SpeciesPackManifest? manifest;
  Object? failure;
  void Function()? onFetch;

  /// Holds the answer back, as a connection that hangs does.
  Completer<void>? gate;

  @override
  Future<SpeciesPackManifest?> fetch() async {
    onFetch?.call();
    await gate?.future;
    if (failure != null) throw failure!;
    return manifest;
  }
}

class _Downloader extends SpeciesPackDownloader {
  Object? failure;
  Completer<void>? gate;
  var calls = 0;
  final downloaded = <String>[];

  @override
  Future<void> downloadFile({
    required Uri url,
    required PackFile file,
    required File dest,
    void Function(int receivedForThisFile)? onProgress,
    bool Function()? isCancelled,
  }) async {
    calls++;
    if (isCancelled?.call() ?? false) {
      throw const PackDownloadException(PackDownloadFailure.cancelled);
    }
    await gate?.future;
    onProgress?.call(file.size ~/ 2);
    if (failure != null) throw failure!;
    await dest.writeAsString('x');
    downloaded.add(file.name);
    onProgress?.call(file.size);
  }
}

class _Store extends SpeciesPackStore {
  _Store(this.base) : super(supportPath: () async => base, engine: 'coreml');

  InstalledPack? current;
  var installs = 0;
  var removals = 0;
  var adopted = 0;

  /// Whether the pack is being changed with analysis held, read at each
  /// install and removal.
  bool Function() changing = () => false;
  final heldAtInstall = <bool>[];
  final heldAtRemoval = <bool>[];

  Object? installedFailure;

  /// The diver model's path in each pack installed, null for none.
  String? peoplePath;

  @override
  Future<InstalledPack?> installed() async {
    if (installedFailure != null) throw installedFailure!;
    return current;
  }

  @override
  Future<InstalledPack> install(SpeciesPackManifest manifest) async {
    installs++;
    heldAtInstall.add(changing());
    return current = InstalledPack(
      manifest: manifest,
      directory: '/pack',
      detectorPaths: const ['/pack/d'],
      classifierPath: '/pack/c',
      peopleDetectorPath: peoplePath,
    );
  }

  /// The names file each adoption moved in, null where it had none.
  final adoptedNames = <String?>[];

  /// The installed pack each adoption was given.
  final adoptedFrom = <InstalledPack>[];
  PackNames names = PackNames.empty;

  @override
  String namesDownloadPath(InstalledPack pack) =>
      p.join(base, 'names.json.download');

  final String base;

  /// Whether the pack's names file is on disk.
  var namesOnDisk = true;

  @override
  Future<bool> hasNames(InstalledPack pack) async => namesOnDisk;

  @override
  Future<PackNames> readNames(InstalledPack pack) async =>
      pack.manifest.namesEntry == null ? PackNames.empty : names;

  @override
  Future<InstalledPack> adoptManifest(
    InstalledPack pack,
    SpeciesPackManifest manifest, {
    File? names,
  }) async {
    adopted++;
    adoptedNames.add(names?.path);
    adoptedFrom.add(pack);
    return current = InstalledPack(
      manifest: manifest,
      directory: pack.directory,
      detectorPaths: pack.detectorPaths,
      classifierPath: pack.classifierPath,
    );
  }

  /// Holds a removal until completed.
  Completer<void>? removeGate;

  @override
  Future<void> remove() async {
    await removeGate?.future;
    removals++;
    heldAtRemoval.add(changing());
    current = null;
  }

  /// Each read is a walk over the whole pack on a device.
  var sizeReads = 0;

  /// Holds a check where it measures an installed pack, before its fetch,
  /// until completed.
  Completer<void>? sizeGate;

  @override
  Future<int> sizeBytes() async {
    sizeReads++;
    await sizeGate?.future;
    return current == null ? 0 : 123;
  }
}

class _Service extends RecordingIdentificationService {
  var packChanges = 0;
  var changing = false;

  @override
  Future<T> changePack<T>(Future<T> Function() change) async {
    packChanges++;
    changing = true;
    try {
      return await change();
    } finally {
      changing = false;
    }
  }
}

SpeciesPackManifest _manifest({String version = '2026.11.1'}) =>
    SpeciesPackManifest.parse(manifestJson((m) => m['packVersion'] = version));

/// The test pack, measured, as a device installs it before names exist.
SpeciesPackManifest _measured() => SpeciesPackManifest.parse(
  manifestJson(
    (m) => (m['naming']! as Map<String, Object?>)['provisional'] = false,
  ),
);

/// [_measured] republished with a names file (issue #5448); with
/// [suggestScore], a bar changed too, which is never taken in place.
SpeciesPackManifest _withNames({double? suggestScore}) =>
    SpeciesPackManifest.parse(
      manifestJson((m) {
        final naming = m['naming']! as Map<String, Object?>;
        naming['provisional'] = false;
        if (suggestScore != null) naming['suggestScore'] = suggestScore;
        (m['files']! as List).add({
          'name': SpeciesPackManifest.namesFile,
          'engine': SpeciesPackManifest.sharedEngine,
          'size': 9,
          'sha256': 'd' * 64,
        });
      }),
    );

void main() {
  late Directory root;
  late FakeEngine engine;
  late _Client client;
  late _Downloader downloader;
  late _Store store;
  late _Service service;
  late SharedPreferences prefs;
  late ProviderContainer container;
  var renames = 0;

  ProviderContainer makeContainer() => ProviderContainer(
    overrides: [
      visionEngineProvider.overrideWithValue(engine),
      speciesPackManifestClientProvider.overrideWithValue(client),
      speciesPackDownloaderProvider.overrideWithValue(downloader),
      speciesPackStoreProvider.overrideWithValue(store),
      mediaIdentificationServiceProvider.overrideWithValue(service),
      sharedPreferencesProvider.overrideWithValue(prefs),
      packSpeciesRenameProvider.overrideWithValue(
        ({bool join = false}) async => renames++,
      ),
    ],
  );

  /// Swaps the engine for one that can fetch a hardware engine.
  _HardwareEngine useHardwareEngine({
    bool offers = true,
    bool arrives = true,
    bool throws = false,
    bool askingThrows = false,
  }) {
    final hardware = _HardwareEngine(
      offers: offers,
      arrives: arrives,
      throws: throws,
      askingThrows: askingThrows,
    );
    container.dispose();
    engine = hardware;
    container = makeContainer();
    return hardware;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pack_controller');
    renames = 0;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    engine = FakeEngine();
    client = _Client()..manifest = _manifest();
    downloader = _Downloader();
    store = _Store(root.path);
    service = _Service();
    store.changing = () => service.changing;
    container = makeContainer();
  });
  tearDown(() async {
    container.dispose();
    await deleteTempDir(root);
  });

  SpeciesPackController controller() =>
      container.read(speciesPackControllerProvider.notifier);
  SpeciesPackState state() => container.read(speciesPackControllerProvider);

  test('a device that cannot run the models says why', () async {
    engine.available = VisionAvailability.deviceNotEligible;
    await controller().refresh();
    expect(
      state(),
      isA<PackUnsupported>().having(
        (s) => s.reason,
        'reason',
        VisionAvailability.deviceNotEligible,
      ),
    );
  });

  test('nothing published', () async {
    client.manifest = null;
    await controller().refresh();
    expect(state(), isA<PackNotPublished>());
  });

  test('a pack with no models for this engine', () async {
    client.manifest = SpeciesPackManifest.parse(
      manifestJson((m) {
        final files = (m['files']! as List).cast<Map<String, Object?>>();
        for (final f in files) {
          if (f['engine'] == 'coreml') f['engine'] = 'onnx';
        }
      }),
    );
    await controller().refresh();
    expect(state(), isA<PackNotForThisDevice>());
  });

  test('a newer format asks for an app update', () async {
    client.failure = const PackDownloadException(
      PackDownloadFailure.unsupportedFormat,
    );
    await controller().refresh();
    expect(state(), isA<PackNeedsAppUpdate>());
  });

  test(
    'an unexpected error while checking ends as failed, not checking',
    () async {
      client.failure = StateError('broken');
      await controller().refresh();
      expect(state(), isA<PackFailed>());
    },
  );

  test('a local failure while checking is not taken for no connection '
      '(issue #5477)', () async {
    store.installedFailure = const FileSystemException('disk');
    await controller().refresh();
    expect(
      state(),
      isA<PackFailed>()
          .having((s) => s.bytes, 'bytes', 0)
          .having(
            (s) => s.reason,
            'reason',
            isNot(PackDownloadFailure.network),
          ),
    );
  });

  test('a manifest request that cannot connect is a network failure', () async {
    client.failure = const PackDownloadException(PackDownloadFailure.network);
    await controller().refresh();
    expect(
      state(),
      isA<PackFailed>().having(
        (s) => s.reason,
        'reason',
        PackDownloadFailure.network,
      ),
    );
  });

  test('a published pack not yet downloaded quotes its size', () async {
    await controller().refresh();
    final s = state() as PackNotInstalled;
    expect(s.bytes, _manifest().downloadBytesFor('coreml'));
    expect(s.resumable, isFalse);
  });

  test('downloading reports progress and ends installed', () async {
    await controller().refresh();
    final seen = <SpeciesPackState>[];
    final sub = container.listen(
      speciesPackControllerProvider,
      (_, next) => seen.add(next),
    );
    addTearDown(sub.close);
    await controller().download();

    expect(seen.whereType<PackDownloading>(), isNotEmpty);
    final last = seen.whereType<PackDownloading>().last;
    expect(last.received, last.total);
    expect(state(), isA<PackInstalled>());
    expect((state() as PackInstalled).version, '2026.11.1');
    expect(downloader.downloaded, hasLength(5));
    expect(store.installs, 1);
    expect(service.packChanges, 1);
  });

  test('a failed download can be continued', () async {
    await controller().refresh();
    downloader.failure = const PackDownloadException(
      PackDownloadFailure.network,
    );
    await controller().download();
    expect(
      state(),
      isA<PackFailed>().having(
        (s) => s.reason,
        'reason',
        PackDownloadFailure.network,
      ),
    );
    // The first file's part is left in staging.
    final staging = await store.staging('2026.11.1');
    await File(
      p.join(staging.path, 'detector.coreml.zip.part'),
    ).writeAsString('x');
    await controller().refresh();
    expect((state() as PackNotInstalled).resumable, isTrue);
  });

  test('a full disk is its own failure', () async {
    await controller().refresh();
    downloader.failure = const PackDownloadException(
      PackDownloadFailure.storage,
    );
    await controller().download();
    expect((state() as PackFailed).reason, PackDownloadFailure.storage);
  });

  test('cancelling stops the download', () async {
    await controller().refresh();
    controller().cancel();
    await controller().download();
    // A cancel before the start is dropped: a new download begins fresh.
    expect(state(), isA<PackInstalled>());

    store.current = null;
    await controller().refresh();
    downloader.failure = null;
    final pending = controller().download();
    controller().cancel();
    await pending;
    // Cancelling is not a failure: the page offers the download again.
    expect(state(), isA<PackNotInstalled>());
  });

  test('installing prepares the models once, as part of it', () async {
    await controller().refresh();
    final seen = <SpeciesPackState>[];
    final sub = container.listen(
      speciesPackControllerProvider,
      (_, next) => seen.add(next),
    );
    addTearDown(sub.close);
    await controller().download();
    expect(seen.whereType<PackInstalling>(), isNotEmpty);
    expect(engine.loads.single.detectors.single.path, '/pack/d');
    expect(engine.unloads, 1);
    expect(state(), isA<PackInstalled>());
  });

  group('installing a pack with a diver model', () {
    setUp(() {
      addTearDown(resetDiverDetectionEnabled);
      client.manifest = SpeciesPackManifest.parse(
        manifestJson(addPeopleDetector),
      );
      store.peoplePath = '/pack/people';
    });

    test('prepares the diver model too when diver detection is on', () async {
      diverDetectionEnabled = true;
      await controller().refresh();
      await controller().download();
      expect(engine.loads.single.peopleDetector?.detector.path, '/pack/people');
      expect(state(), isA<PackInstalled>());
    });

    test('leaves the diver model out when diver detection is off', () async {
      diverDetectionEnabled = false;
      await controller().refresh();
      await controller().download();
      expect(engine.loads.single.peopleDetector, isNull);
      expect(state(), isA<PackInstalled>());
    });
  });

  group('a device whose engine can fetch a hardware engine (Windows ML)', () {
    test('fetches it as part of installing, before the models load', () async {
      final hardware = useHardwareEngine();
      await controller().refresh();
      await controller().download();
      expect(hardware.events.take(2), ['fetch', 'load']);
      expect(state(), isA<PackInstalled>());
    });

    test('identification is not held while the engine downloads', () async {
      // An engine can be hundreds of megabytes; analysis is held only for
      // the pack's own install.
      final hardware = useHardwareEngine();
      bool? heldWhileFetching;
      hardware.whileFetching = () => heldWhileFetching = service.changing;
      await controller().refresh();
      await controller().download();
      expect(heldWhileFetching, isFalse);
      expect(hardware.events.take(2), ['fetch', 'load']);
    });

    test('an engine that does not arrive still installs the pack', () async {
      final hardware = useHardwareEngine(arrives: false);
      await controller().refresh();
      await controller().download();
      expect(hardware.events.first, 'fetch');
      expect(state(), isA<PackInstalled>());
    });

    test('a fetch that throws still installs the pack', () async {
      useHardwareEngine(throws: true);
      await controller().refresh();
      await controller().download();
      expect(state(), isA<PackInstalled>());
    });

    test('the page is told the download fetches an engine', () async {
      useHardwareEngine();
      expect(await controller().downloadFetchesHardwareEngine(), isTrue);
    });

    test('when asking fails, the page shows the plain confirmation', () async {
      useHardwareEngine(askingThrows: true);
      expect(await controller().downloadFetchesHardwareEngine(), isFalse);
    });

    test('with nothing to fetch the page is told so', () async {
      useHardwareEngine(offers: false);
      expect(await controller().downloadFetchesHardwareEngine(), isFalse);
    });

    test('with no engine to fetch, nothing is fetched', () async {
      final hardware = useHardwareEngine(offers: false);
      await controller().refresh();
      await controller().download();
      expect(hardware.events, isNot(contains('fetch')));
      expect(state(), isA<PackInstalled>());
    });
  });

  test('an engine that cannot fetch hardware engines fetches none', () async {
    expect(await controller().downloadFetchesHardwareEngine(), isFalse);
  });

  test('a pack whose models do not load is not left installed', () async {
    await controller().refresh();
    engine.loadFailure = Exception('not a model');
    await controller().download();
    expect(state(), isA<PackFailed>());
    expect(store.removals, 1);
    expect(store.current, isNull);
  });

  test(
    'coming back to the page during a download does not disturb it',
    () async {
      await controller().refresh();
      downloader.gate = Completer<void>();
      final pending = controller().download();
      await pumpEventQueue();
      await controller().refresh();
      expect(state(), isA<PackDownloading>());
      final again = controller().download();
      downloader.gate!.complete();
      await Future.wait([pending, again]);
      expect(downloader.calls, 5);
      expect(store.installs, 1);
      expect(state(), isA<PackInstalled>());
    },
  );

  test('an unexpected failure ends the download as failed', () async {
    await controller().refresh();
    downloader.failure = StateError('broken');
    await controller().download();
    expect(state(), isA<PackFailed>());
  });

  test(
    'installed shows the version and an update when one is published',
    () async {
      await controller().refresh();
      await controller().download();
      client.manifest = _manifest(version: '2026.12.1');
      await controller().refresh();
      final s = state() as PackInstalled;
      expect(s.version, '2026.11.1');
      expect(s.updateBytes, _manifest().downloadBytesFor('coreml'));
    },
  );

  test('the pack is installed and removed with analysis held', () async {
    await controller().refresh();
    await controller().download();
    await controller().remove();
    expect(store.heldAtInstall, [true]);
    expect(store.heldAtRemoval, [true]);
  });

  test('removing goes back to not installed', () async {
    await controller().refresh();
    await controller().download();
    await controller().remove();
    expect(store.removals, 1);
    expect(state(), isA<PackNotInstalled>());
    expect(service.packChanges, 2);
  });

  test('offline with a pack installed still shows it', () async {
    await controller().refresh();
    await controller().download();
    client.failure = const PackDownloadException(PackDownloadFailure.network);
    await controller().refresh();
    expect(state(), isA<PackInstalled>());
  });

  group('an installed pack while the update check waits (issue #5477)', () {
    /// Installs the published pack, then holds the next check open. The
    /// controller starts over, as at the next launch of the app.
    Future<Completer<void>> installThenHang() async {
      await controller().refresh();
      await controller().download();
      container.dispose();
      container = makeContainer();
      expect(state(), isA<PackChecking>());
      return client.gate = Completer<void>();
    }

    test('shows from the device before the check answers', () async {
      final gate = await installThenHang();
      final refreshing = controller().refresh();
      await pumpEventQueue();
      expect(
        state(),
        isA<PackInstalled>()
            .having((s) => s.version, 'version', '2026.11.1')
            .having((s) => s.bytes, 'bytes', 123),
      );
      expect(controller().credits, _manifest().credits);
      client.failure = const PackDownloadException(PackDownloadFailure.network);
      gate.complete();
      await refreshing;
      expect(state(), isA<PackInstalled>());
    });

    test('a newer pack is offered once the check answers', () async {
      final gate = await installThenHang();
      client.manifest = _manifest(version: '2026.12.1');
      final refreshing = controller().refresh();
      await pumpEventQueue();
      expect((state() as PackInstalled).updateBytes, isNull);
      gate.complete();
      await refreshing;
      expect(
        (state() as PackInstalled).updateBytes,
        _manifest().downloadBytesFor('coreml'),
      );
    });

    test('the pack is measured once per check', () async {
      final gate = await installThenHang();
      store.sizeReads = 0;
      final refreshing = controller().refresh();
      gate.complete();
      await refreshing;
      expect(state(), isA<PackInstalled>());
      expect(store.sizeReads, 1);
    });

    test('an unexpected error while checking keeps it shown', () async {
      final gate = await installThenHang();
      client.failure = StateError('broken');
      final refreshing = controller().refresh();
      gate.complete();
      await refreshing;
      expect(state(), isA<PackInstalled>());
    });

    test(
      'a removal asked for while the check waits ends with no pack',
      () async {
        final gate = await installThenHang();
        final refreshing = controller().refresh();
        await pumpEventQueue();
        expect(state(), isA<PackInstalled>());
        // The removal waits out the check, whose answer comes first.
        final removing = controller().remove();
        await pumpEventQueue();
        client.gate = null;
        gate.complete();
        await Future.wait([refreshing, removing]);
        expect(store.removals, 1);
        expect(state(), isA<PackNotInstalled>());
      },
    );

    test('a removal shows no pack while its own check waits', () async {
      final gate = await installThenHang();
      client.gate = null;
      await controller().refresh();
      expect(state(), isA<PackInstalled>());
      client.gate = gate;
      final removing = controller().remove();
      await pumpEventQueue();
      expect(store.current, isNull);
      expect(state(), isNot(isA<PackInstalled>()));
      gate.complete();
      await removing;
      expect(state(), isA<PackNotInstalled>());
    });

    test(
      'a download while the check waits is not replaced by its answer',
      () async {
        final gate = await installThenHang();
        client.manifest = _manifest(version: '2026.12.1');
        // The check that offers the update answers at once.
        client.gate = null;
        await controller().refresh();
        final hanging = client.gate = Completer<void>();
        final refreshing = controller().refresh();
        await pumpEventQueue();
        downloader.gate = Completer<void>();
        final downloading = controller().download();
        await pumpEventQueue();
        expect(state(), isA<PackDownloading>());
        hanging.complete();
        gate.complete();
        await refreshing;
        expect(state(), isA<PackDownloading>());
        downloader.gate!.complete();
        await downloading;
        expect(
          state(),
          isA<PackInstalled>().having((s) => s.version, 'version', '2026.12.1'),
        );
      },
    );
  });

  group('a republished manifest of the installed version (issue #4721)', () {
    // Levels are read only from measured bars.
    SpeciesPackManifest measured() => SpeciesPackManifest.parse(
      manifestJson(
        (m) => (m['naming']! as Map<String, Object?>)['provisional'] = false,
      ),
    );
    SpeciesPackManifest withLevels({double suggestScore = 0.50}) =>
        SpeciesPackManifest.parse(
          manifestJson((m) {
            final naming = m['naming']! as Map<String, Object?>;
            naming['provisional'] = false;
            naming['suggestScore'] = suggestScore;
            naming['levels'] = [
              {
                'id': 'balanced',
                'target': 0.75,
                'suggestScore': 0.4,
                'suggestScoreNoLocation': 0.6,
                'precision': 0.8,
              },
            ];
            m['credits'] = [
              {'name': 'New', 'licence': 'MIT', 'text': ''},
            ];
          }),
        );

    test('is taken in place, with nothing downloaded', () async {
      client.manifest = measured();
      await controller().refresh();
      await controller().download();
      await container.read(installedSpeciesPackProvider.future);
      final downloads = downloader.calls;
      client.manifest = withLevels();
      store.sizeReads = 0;

      final changes = service.packChanges;

      await controller().refresh();

      expect(store.adopted, 1);
      // Taken with identification paused: it may delete a diver model an
      // analysis is using (issue #5887).
      expect(service.packChanges, changes + 1);
      // Once to show the pack, once more after its manifest was rewritten.
      expect(store.sizeReads, 2);
      expect(downloader.calls, downloads);
      final installed = state() as PackInstalled;
      expect(installed.updateBytes, isNull);
      expect(installed.credits.single.name, 'New');
      final pack = await container.read(installedSpeciesPackProvider.future);
      expect(pack!.manifest.naming.levels, hasLength(1));
    });

    test('that only adds another engine\'s files is taken in place', () async {
      client.manifest = measured();
      await controller().refresh();
      await controller().download();
      await container.read(installedSpeciesPackProvider.future);
      final downloads = downloader.calls;
      client.manifest = SpeciesPackManifest.parse(
        manifestJson((m) {
          (m['naming']! as Map<String, Object?>)['provisional'] = false;
          (m['files']! as List).add({
            'name': 'classifier.onnx.zip',
            'engine': 'onnx',
            'size': 1,
            'sha256': 'c' * 64,
          });
        }),
      );

      await controller().refresh();

      expect(store.adopted, 1);
      expect(downloader.calls, downloads);
      expect((state() as PackInstalled).updateBytes, isNull);
    });

    // Issue #5448: names reach a device that has the pack without the pack.
    group('that only adds names', () {
      test('downloads the names file alone and takes the manifest', () async {
        client.manifest = measured();
        await controller().refresh();
        await controller().download();
        await container.read(installedSpeciesPackProvider.future);
        downloader.downloaded.clear();
        store.names = const PackNames({
          2: {'de': 'Braunes Schwalbenschwanz'},
        });
        client.manifest = _withNames();

        await controller().refresh();

        expect(downloader.downloaded, [SpeciesPackManifest.namesFile]);
        expect(store.adopted, 1);
        expect(store.adoptedNames.single, endsWith('names.json.download'));
        expect((state() as PackInstalled).updateBytes, isNull);
        final names = await container.read(packNamesProvider.future);
        expect(names.nameFor(2, 'de'), 'Braunes Schwalbenschwanz');
      });

      test(
        'the pack is read again for the adoption, as it stands then',
        () async {
          client.manifest = measured();
          await controller().refresh();
          await controller().download();
          await container.read(installedSpeciesPackProvider.future);
          client.manifest = _withNames();
          downloader.gate = Completer<void>();

          final check = controller().refresh();
          await pumpEventQueue();
          // The diver model taken while the names download (issue #5887).
          final before = store.current!;
          store.current = InstalledPack(
            manifest: before.manifest,
            directory: before.directory,
            detectorPaths: before.detectorPaths,
            classifierPath: before.classifierPath,
            peopleDetectorPath: '/pack/detector-people',
          );
          downloader.gate!.complete();
          await check;

          expect(
            store.adoptedFrom.single.peopleDetectorPath,
            '/pack/detector-people',
          );
        },
      );

      test(
        'a pack replaced during the names download is not adopted into',
        () async {
          client.manifest = measured();
          await controller().refresh();
          await controller().download();
          await container.read(installedSpeciesPackProvider.future);
          client.manifest = _withNames();
          downloader.gate = Completer<void>();

          final check = controller().refresh();
          await pumpEventQueue();
          final before = store.current!;
          store.current = InstalledPack(
            manifest: before.manifest,
            directory: '/another-version',
            detectorPaths: before.detectorPaths,
            classifierPath: before.classifierPath,
          );
          downloader.gate!.complete();
          await check;

          expect(store.adopted, 0);
        },
      );

      test('a failed names download leaves the old manifest', () async {
        client.manifest = measured();
        await controller().refresh();
        await controller().download();
        downloader.failure = const PackDownloadException(
          PackDownloadFailure.network,
        );
        client.manifest = _withNames();

        await controller().refresh();

        expect(store.adopted, 0);
        expect(store.current!.manifest.namesEntry, isNull);
        expect(state(), isA<PackInstalled>());
      });

      test('bring the rename of species still in English', () async {
        client.manifest = measured();
        await controller().refresh();
        await controller().download();
        renames = 0;
        client.manifest = _withNames();

        await controller().refresh();
        await pumpEventQueue();

        expect(renames, 1);
      });

      test('a names file gone from disk is downloaded again', () async {
        client.manifest = _withNames();
        await controller().refresh();
        await controller().download();
        downloader.downloaded.clear();
        store.namesOnDisk = false;

        await controller().refresh();

        expect(downloader.downloaded, [SpeciesPackManifest.namesFile]);
        expect(store.adopted, 1);
      });

      // Review of #5448: a missing names file is fetched again only for
      // the manifest installed, never as a way past a changed pack.
      test('a missing names file never takes a changed pack', () async {
        client.manifest = _withNames();
        await controller().refresh();
        await controller().download();
        downloader.downloaded.clear();
        store.namesOnDisk = false;
        client.manifest = _withNames(suggestScore: 0.55);

        await controller().refresh();

        expect(downloader.downloaded, isEmpty);
        expect(store.adopted, 0);
        expect(store.current!.manifest.naming.suggestScore, 0.50);
      });

      // Review of #5448: a download waits for a check still writing the
      // installed pack's names, so the two never touch the pack at once.
      test('a download waits for a check taking names', () async {
        client.manifest = _measured();
        await controller().refresh();
        await controller().download();
        client.manifest = _withNames();
        downloader.calls = 0;
        downloader.gate = Completer<void>();
        final check = controller().refresh(); // held in the names download
        await pumpEventQueue();

        final download = controller().download();
        await pumpEventQueue();
        expect(state(), isA<PackDownloading>());
        expect(downloader.calls, 1);

        downloader.gate!.complete();
        downloader.gate = null;
        await Future.wait([check, download]);
        expect(store.adopted, 1);
        expect(state(), isA<PackInstalled>());
      });

      test('names already installed are not downloaded again', () async {
        client.manifest = _withNames();
        await controller().refresh();
        await controller().download();
        downloader.downloaded.clear();

        await controller().refresh();

        expect(downloader.downloaded, isEmpty);
        expect(store.adopted, 0);
      });
    });

    test('a fresh install renames species still in English', () async {
      client.manifest = measured();
      await controller().refresh();
      await controller().download();
      await pumpEventQueue();
      expect(renames, 1);
    });

    test('removing during a check ends not installed', () async {
      await controller().refresh();
      await controller().download();
      client.gate = Completer<void>();
      final check = controller().refresh();
      await pumpEventQueue();

      final removed = controller().remove();
      await pumpEventQueue();
      client.gate!.complete();
      client.gate = null;
      await Future.wait([check, removed]);

      expect(state(), isA<PackNotInstalled>());
    });

    // Review of #5448: a remove waits out the check under way, which could
    // otherwise write the names back into the pack it removed.
    test('removing waits for a check under way', () async {
      await controller().refresh();
      await controller().download();
      client.gate = Completer<void>();
      final check = controller().refresh();
      await pumpEventQueue();

      final removed = controller().remove();
      await pumpEventQueue();
      expect(store.removals, 0);

      client.gate!.complete();
      client.gate = null;
      await Future.wait([check, removed]);
      expect(store.removals, 1);
      expect(state(), isA<PackNotInstalled>());
    });

    // Review of #5448: a check that ends while a download runs leaves the
    // download showing, so its button cannot start a second one.
    test('a check ending during a download leaves it showing', () async {
      await controller().refresh();
      client.gate = Completer<void>();
      final check = controller().refresh();
      await pumpEventQueue();
      downloader.gate = Completer<void>();
      final download = controller().download();
      await pumpEventQueue();

      client.gate!.complete();
      client.gate = null;
      await check;
      expect(state(), isA<PackDownloading>());

      downloader.gate!.complete();
      downloader.gate = null;
      await download;
      expect(state(), isA<PackInstalled>());
    });

    // Review of #5448: a download waits for a check under way and takes
    // the manifest it fetched, not the one the page showed before.
    test('a download takes the manifest of the check it waited for', () async {
      await controller().refresh();
      client.manifest = _manifest(version: '2026.12.1');
      client.gate = Completer<void>();
      final check = controller().refresh();
      await pumpEventQueue();

      final download = controller().download();
      await pumpEventQueue();
      client.gate!.complete();
      client.gate = null;
      await Future.wait([check, download]);

      expect(store.current!.manifest.packVersion, '2026.12.1');
      expect((state() as PackInstalled).version, '2026.12.1');
    });

    // Review of #5448: a remove never runs beside a download or install.
    test('removing during a download does nothing', () async {
      await controller().refresh();
      downloader.gate = Completer<void>();
      final download = controller().download();
      await pumpEventQueue();

      await controller().remove();
      expect(store.removals, 0);

      downloader.gate!.complete();
      downloader.gate = null;
      await download;
      expect(state(), isA<PackInstalled>());
    });

    // Review of #5448: a check waits for a removal under way, so it never
    // reads or writes the pack while it is deleted.
    test('a check asked for during a removal waits for it', () async {
      await controller().refresh();
      await controller().download();
      var fetches = 0;
      client.onFetch = () => fetches++;
      store.removeGate = Completer<void>();
      final removed = controller().remove();
      await pumpEventQueue();

      final check = controller().refresh();
      await pumpEventQueue();
      expect(fetches, 0);

      store.removeGate!.complete();
      store.removeGate = null;
      await Future.wait([removed, check]);
      expect(store.removals, 1);
      expect(state(), isA<PackNotInstalled>());
    });

    // Review of #5448: a remove and a download asked for during one check
    // never run at once; the download waits for the removal.
    test(
      'a remove and a download asked for during a check never overlap',
      () async {
        await controller().refresh();
        await controller().download();
        client.manifest = _manifest(version: '2026.12.1');
        await controller().refresh(); // the page offers the update
        client.gate = Completer<void>();
        final check = controller().refresh();
        await pumpEventQueue();
        store.removeGate = Completer<void>();
        downloader.calls = 0;

        final removed = controller().remove();
        final download = controller().download();
        await pumpEventQueue();
        client.gate!.complete();
        client.gate = null;
        await pumpEventQueue();
        expect(downloader.calls, 0);

        store.removeGate!.complete();
        store.removeGate = null;
        await Future.wait([check, removed, download]);
        expect(store.removals, 1);
        expect(downloader.calls, greaterThan(0));
        expect((state() as PackInstalled).version, '2026.12.1');
      },
    );

    test('two removes asked for during a check remove once', () async {
      await controller().refresh();
      await controller().download();
      client.gate = Completer<void>();
      final check = controller().refresh();
      await pumpEventQueue();

      final first = controller().remove();
      final second = controller().remove();
      client.gate!.complete();
      client.gate = null;
      await Future.wait([check, first, second]);

      expect(store.removals, 1);
    });

    // Review of #5448: an update withdrawn while the page offered it leaves
    // the installed pack as it is, with nothing downloaded.
    test('a download of the version installed downloads nothing', () async {
      await controller().refresh();
      await controller().download();
      final installs = store.installs;
      client.manifest = _manifest(version: '2026.12.1');
      await controller().refresh(); // the page offers the update
      client.manifest = _manifest();
      client.gate = Completer<void>();
      final check = controller().refresh(); // finds it withdrawn
      await pumpEventQueue();
      downloader.downloaded.clear();

      final download = controller().download();
      await pumpEventQueue();
      client.gate!.complete();
      client.gate = null;
      await Future.wait([check, download]);

      expect(downloader.downloaded, isEmpty);
      expect(store.installs, installs);
      expect((state() as PackInstalled).version, '2026.11.1');
    });

    test('a check asked for during another waits for it', () async {
      var fetches = 0;
      client.onFetch = () => fetches++;
      await Future.wait([controller().refresh(), controller().refresh()]);
      expect(fetches, 1);
      await controller().refresh();
      expect(fetches, 2);
    });

    test('without a pack there are no names', () async {
      expect(await container.read(packNamesProvider.future), PackNames.empty);
    });

    test('that changes a bar is not taken', () async {
      client.manifest = measured();
      await controller().refresh();
      await controller().download();
      client.manifest = withLevels(suggestScore: 0.55);

      await controller().refresh();

      expect(store.adopted, 0);
      expect(store.current!.manifest.naming.levels, isEmpty);
      expect((state() as PackInstalled).updateBytes, isNull);
    });
  });

  // Issue #5448: names reach a device that never opens the pack's page.
  group('the background check', () {
    final morning = DateTime.utc(2026, 12, 6, 8);
    var fetches = 0;

    setUp(() {
      fetches = 0;
      client.onFetch = () => fetches++;
    });

    Future<void> installPack() async {
      await controller().refresh();
      await controller().download();
      fetches = 0;
    }

    test('with no pack installed fetches nothing', () async {
      await controller().checkInBackground(now: () => morning);
      expect(fetches, 0);
      expect(prefs.getInt(SettingsKeys.speciesPackLastCheck), isNull);
    });

    test('checks and remembers when', () async {
      await installPack();
      await controller().checkInBackground(now: () => morning);
      expect(fetches, 1);
      expect(
        prefs.getInt(SettingsKeys.speciesPackLastCheck),
        morning.millisecondsSinceEpoch,
      );
    });

    test('checks at most once a day', () async {
      await installPack();
      await controller().checkInBackground(now: () => morning);
      await controller().checkInBackground(
        now: () => morning.add(const Duration(hours: 23)),
      );
      expect(fetches, 1);
      await controller().checkInBackground(
        now: () => morning.add(const Duration(hours: 25)),
      );
      expect(fetches, 2);
    });

    test('a check stored ahead of the clock is due', () async {
      await installPack();
      await prefs.setInt(
        SettingsKeys.speciesPackLastCheck,
        morning.add(const Duration(days: 300)).millisecondsSinceEpoch,
      );
      await controller().checkInBackground(now: () => morning);
      expect(fetches, 1);
    });

    test(
      'a check that joins one which read the manifest is remembered',
      () async {
        await installPack();
        store.sizeGate = Completer<void>();
        final page = controller().refresh(); // waits, then fetches
        await pumpEventQueue();

        final background = controller().checkInBackground(now: () => morning);
        await pumpEventQueue();
        store.sizeGate!.complete();
        store.sizeGate = null;
        await Future.wait([page, background]);

        expect(fetches, 1);
        expect(
          prefs.getInt(SettingsKeys.speciesPackLastCheck),
          morning.millisecondsSinceEpoch,
        );
      },
    );

    test('never throws when the pack cannot be read', () async {
      store.installedFailure = const FileSystemException('disk');
      await controller().checkInBackground(now: () => morning);
      expect(fetches, 0);
      expect(prefs.getInt(SettingsKeys.speciesPackLastCheck), isNull);
    });

    test('a check that read nothing is not remembered', () async {
      await installPack();
      await controller().refresh(); // read the manifest
      engine.available = VisionAvailability.deviceNotEligible;

      await controller().checkInBackground(now: () => morning);

      expect(prefs.getInt(SettingsKeys.speciesPackLastCheck), isNull);
    });

    // Review of #5448: names that did not download are tried again at the
    // next launch, not a day later.
    test('a check whose names did not arrive is not remembered', () async {
      client.manifest = _measured();
      await installPack();
      client.manifest = _withNames();
      downloader.failure = const PackDownloadException(
        PackDownloadFailure.network,
      );

      await controller().checkInBackground(now: () => morning);

      expect(fetches, 1);
      expect(prefs.getInt(SettingsKeys.speciesPackLastCheck), isNull);
    });

    // Review of #5448: a names file that fails its checksum fails again,
    // so the check counts for the day rather than repeating the download
    // at every launch.
    test('a names file that fails its checksum is remembered', () async {
      client.manifest = _measured();
      await installPack();
      client.manifest = _withNames();
      downloader.failure = const PackDownloadException(
        PackDownloadFailure.checksumMismatch,
      );

      await controller().checkInBackground(now: () => morning);

      expect(
        prefs.getInt(SettingsKeys.speciesPackLastCheck),
        morning.millisecondsSinceEpoch,
      );
    });

    test('a failed fetch is not remembered', () async {
      await installPack();
      client.failure = const PackDownloadException(PackDownloadFailure.network);
      await controller().checkInBackground(now: () => morning);
      expect(prefs.getInt(SettingsKeys.speciesPackLastCheck), isNull);
    });

    test('a newer pack is offered, never downloaded', () async {
      await installPack();
      final installs = store.installs;
      downloader.downloaded.clear();
      client.manifest = _manifest(version: '2026.12.1');

      await controller().checkInBackground(now: () => morning);

      expect(downloader.downloaded, isEmpty);
      expect(store.installs, installs);
      expect((state() as PackInstalled).updateBytes, isNotNull);
    });
  });
}

/// [FakeEngine] that can fetch a hardware engine, recording `fetch` among
/// its events.
class _HardwareEngine extends FakeEngine implements HardwareEngineSource {
  _HardwareEngine({
    required this.offers,
    required this.arrives,
    required this.throws,
    this.askingThrows = false,
  });

  final bool offers;
  final bool arrives;
  final bool throws;

  /// Whether asking if there is an engine to fetch fails.
  final bool askingThrows;

  /// Asked while fetching, to see what else is going on.
  void Function()? whileFetching;

  @override
  Future<bool> offersEngineToFetch() async {
    if (askingThrows) throw StateError('Windows ML failed');
    return offers;
  }

  @override
  Future<bool> fetchEngine() async {
    events.add('fetch');
    whileFetching?.call();
    if (throws) throw StateError('Windows ML failed');
    return arrives;
  }
}
