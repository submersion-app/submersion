import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';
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

  /// Holds the answer back, as a connection that hangs does.
  Completer<void>? gate;

  @override
  Future<SpeciesPackManifest?> fetch() async {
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
  _Store(String root) : super(supportPath: () async => root, engine: 'coreml');

  InstalledPack? current;
  var installs = 0;
  var removals = 0;
  var adopted = 0;

  /// Whether the pack is being changed with analysis held, read at each
  /// install and removal.
  bool Function() changing = () => false;
  final heldAtInstall = <bool>[];
  final heldAtRemoval = <bool>[];

  @override
  Future<InstalledPack?> installed() async => current;

  @override
  Future<InstalledPack> install(SpeciesPackManifest manifest) async {
    installs++;
    heldAtInstall.add(changing());
    return current = InstalledPack(
      manifest: manifest,
      directory: '/pack',
      detectorPaths: const ['/pack/d'],
      classifierPath: '/pack/c',
    );
  }

  @override
  Future<InstalledPack> adoptManifest(
    InstalledPack pack,
    SpeciesPackManifest manifest,
  ) async {
    adopted++;
    return current = InstalledPack(
      manifest: manifest,
      directory: pack.directory,
      detectorPaths: pack.detectorPaths,
      classifierPath: pack.classifierPath,
    );
  }

  /// Holds a removal open.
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

  @override
  Future<int> sizeBytes() async {
    sizeReads++;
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

void main() {
  late Directory root;
  late FakeEngine engine;
  late _Client client;
  late _Downloader downloader;
  late _Store store;
  late _Service service;
  late ProviderContainer container;

  ProviderContainer makeContainer() => ProviderContainer(
    overrides: [
      visionEngineProvider.overrideWithValue(engine),
      speciesPackManifestClientProvider.overrideWithValue(client),
      speciesPackDownloaderProvider.overrideWithValue(downloader),
      speciesPackStoreProvider.overrideWithValue(store),
      mediaIdentificationServiceProvider.overrideWithValue(service),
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
      'a removal while the check waits is not undone by its answer',
      () async {
        final gate = await installThenHang();
        final refreshing = controller().refresh();
        await pumpEventQueue();
        expect(state(), isA<PackInstalled>());
        // Remove's own check answers at once.
        client.gate = null;
        await controller().remove();
        expect(state(), isA<PackNotInstalled>());
        gate.complete();
        await refreshing;
        expect(state(), isA<PackNotInstalled>());
      },
    );

    test('an update cannot start while a removal runs', () async {
      client.gate = null;
      await controller().refresh();
      await controller().download();
      client.manifest = _manifest(version: '2026.12.1');
      await controller().refresh();
      expect((state() as PackInstalled).updateBytes, isNotNull);
      final downloads = downloader.calls;
      final gate = store.removeGate = Completer<void>();
      final removing = controller().remove();
      await pumpEventQueue();
      await controller().download();
      await controller().remove();
      expect(downloader.calls, downloads);
      expect(state(), isNot(isA<PackDownloading>()));
      gate.complete();
      await removing;
      expect(store.removals, 1);
      expect(state(), isA<PackNotInstalled>());
    });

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

      await controller().refresh();

      expect(store.adopted, 1);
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
