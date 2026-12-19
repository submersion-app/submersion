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
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_model_controller.dart';
import 'package:submersion/features/species_id/presentation/providers/pack_names_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';

import '../../../helpers/temp_dir.dart';
import '../data/fake_vision_engine.dart';
import '../domain/manifest_fixture.dart';
import 'species_id_fakes.dart';

final _plain = SpeciesPackManifest.parse(manifestJson());
final _withPeople = SpeciesPackManifest.parse(
  manifestJson((m) => addPeopleDetector(m)),
);

class _Client extends SpeciesPackManifestClient {
  _Client() : super(url: Uri.parse('https://example.test/pack/manifest.json'));

  SpeciesPackManifest? manifest;

  @override
  Future<SpeciesPackManifest?> fetch() async => manifest;
}

class _Downloader extends SpeciesPackDownloader {
  Object? failure;
  Completer<void>? gate;
  final downloaded = <String>[];

  @override
  Future<void> downloadFile({
    required Uri url,
    required PackFile file,
    required File dest,
    void Function(int receivedForThisFile)? onProgress,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(file.size ~/ 2);
    await gate?.future;
    if (isCancelled?.call() ?? false) {
      throw const PackDownloadException(PackDownloadFailure.cancelled);
    }
    if (failure != null) throw failure!;
    await dest.writeAsString('x');
    downloaded.add(file.name);
    onProgress?.call(file.size);
  }
}

class _Store extends SpeciesPackStore {
  _Store(this.base) : super(supportPath: () async => base, engine: 'coreml');

  final String base;
  InstalledPack? current;
  final taken = <String>[];

  @override
  Future<InstalledPack?> installed() async => current;

  @override
  Future<InstalledPack> adoptManifest(
    InstalledPack pack,
    SpeciesPackManifest manifest, {
    File? names,
  }) async => current = InstalledPack(
    manifest: manifest,
    directory: pack.directory,
    detectorPaths: pack.detectorPaths,
    classifierPath: pack.classifierPath,
  );

  @override
  String peopleModelDownloadPath(
    InstalledPack pack,
    SpeciesPackManifest manifest,
  ) => p.join(base, 'people.download');

  @override
  Future<InstalledPack> adoptPeopleModel(
    InstalledPack pack,
    SpeciesPackManifest manifest,
    File zip,
  ) async {
    taken.add(p.basename(zip.path));
    return current = InstalledPack(
      manifest: manifest,
      directory: pack.directory,
      detectorPaths: pack.detectorPaths,
      classifierPath: pack.classifierPath,
      peopleDetectorPath: '/pack/detector-people/detector-people.mlpackage',
    );
  }

  @override
  Future<int> sizeBytes() async => 123;
}

class _Service extends RecordingIdentificationService {
  var packChanges = 0;

  @override
  Future<T> changePack<T>(Future<T> Function() change) async {
    packChanges++;
    return change();
  }
}

InstalledPack _pack(SpeciesPackManifest manifest) => InstalledPack(
  manifest: manifest,
  directory: '/pack',
  detectorPaths: const ['/pack/d'],
  classifierPath: '/pack/c',
);

/// The diver model offered to an installed pack and downloaded when the
/// diver asks (issue #5887).
void main() {
  late Directory root;
  late _Client client;
  late _Downloader downloader;
  late _Store store;
  late _Service service;
  late ProviderContainer container;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('diver_model');
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    diverDetectionEnabled = true;
    addTearDown(resetDiverDetectionEnabled);
    client = _Client()..manifest = _withPeople;
    downloader = _Downloader();
    store = _Store(root.path)..current = _pack(_plain);
    service = _Service();
    container = ProviderContainer(
      overrides: [
        visionEngineProvider.overrideWithValue(FakeEngine()),
        speciesPackManifestClientProvider.overrideWithValue(client),
        speciesPackDownloaderProvider.overrideWithValue(downloader),
        speciesPackStoreProvider.overrideWithValue(store),
        mediaIdentificationServiceProvider.overrideWithValue(service),
        sharedPreferencesProvider.overrideWithValue(prefs),
        packSpeciesRenameProvider.overrideWithValue(
          ({bool join = false}) async {},
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await deleteTempDir(root);
  });

  Future<DiverModelState> offer() async {
    await container.read(speciesPackControllerProvider.notifier).refresh();
    await container.read(installedSpeciesPackProvider.future);
    return container.read(diverModelControllerProvider);
  }

  test('a republish adding the diver model offers it, with its size', () async {
    final state = await offer();

    expect(state, isA<DiverModelOffered>());
    expect((state as DiverModelOffered).bytes, 50000000);
  });

  test('the background check never downloads it', () async {
    await offer();
    await container.read(speciesPackControllerProvider.notifier).refresh();

    expect(
      downloader.downloaded,
      isNot(contains('detector-people.coreml.zip')),
    );
    expect(store.taken, isEmpty);
  });

  test('downloading takes the model and the offer goes', () async {
    await offer();

    await container.read(diverModelControllerProvider.notifier).download();
    await container.read(installedSpeciesPackProvider.future);

    expect(downloader.downloaded, ['detector-people.coreml.zip']);
    expect(store.taken, ['people.download']);
    expect(service.packChanges, 1);
    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelNotOffered>(),
    );
  });

  test('while downloading it shows progress', () async {
    await offer();
    downloader.gate = Completer<void>();

    final done = container
        .read(diverModelControllerProvider.notifier)
        .download();
    await Future<void>.delayed(Duration.zero);
    final state = container.read(diverModelControllerProvider);
    expect(state, isA<DiverModelDownloading>());
    expect((state as DiverModelDownloading).received, 25000000);
    downloader.gate!.complete();
    await done;
  });

  test('a failed download keeps the offer to try again', () async {
    await offer();
    downloader.failure = const PackDownloadException(
      PackDownloadFailure.network,
    );

    await container.read(diverModelControllerProvider.notifier).download();

    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelFailed>(),
    );
    expect(store.taken, isEmpty);
  });

  test('a cancelled download keeps the offer', () async {
    await offer();
    downloader.gate = Completer<void>();
    final notifier = container.read(diverModelControllerProvider.notifier);

    final done = notifier.download();
    await Future<void>.delayed(Duration.zero);
    notifier.cancel();
    downloader.gate!.complete();
    await done;

    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelOffered>(),
    );
    expect(store.taken, isEmpty);
  });

  test('with diver finding off nothing is offered', () async {
    diverDetectionEnabled = false;

    expect(await offer(), isA<DiverModelNotOffered>());
  });

  test('a pack already holding the model is offered nothing', () async {
    store.current = InstalledPack(
      manifest: _withPeople,
      directory: '/pack',
      detectorPaths: const ['/pack/d'],
      classifierPath: '/pack/c',
      peopleDetectorPath: '/pack/detector-people/detector-people.mlpackage',
    );

    expect(await offer(), isA<DiverModelNotOffered>());
  });
}
