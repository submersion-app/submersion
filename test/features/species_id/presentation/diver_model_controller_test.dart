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

/// [_withPeople] republished again with new credits only.
final _withPeopleRecredited = SpeciesPackManifest.parse(
  manifestJson((m) {
    addPeopleDetector(m);
    m['credits'] = [
      {'name': 'New', 'licence': 'MIT', 'text': ''},
    ];
  }),
);

class _Client extends SpeciesPackManifestClient {
  _Client() : super(url: Uri.parse('https://example.test/pack/manifest.json'));

  SpeciesPackManifest? manifest;

  /// Set to make the fetch fail, as a timeout does.
  Object? failure;

  @override
  Future<SpeciesPackManifest?> fetch() async {
    if (failure != null) throw failure!;
    return manifest;
  }
}

class _Downloader extends SpeciesPackDownloader {
  Object? failure;
  Completer<void>? gate;
  final downloaded = <String>[];

  /// Every download begun, finished or not.
  var started = 0;

  @override
  Future<void> downloadFile({
    required Uri url,
    required PackFile file,
    required File dest,
    void Function(int receivedForThisFile)? onProgress,
    bool Function()? isCancelled,
  }) async {
    started++;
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

  /// The installed and published manifests each take was given.
  final takenWith = <(SpeciesPackManifest, SpeciesPackManifest)>[];

  /// Holds a take, once begun, until completed.
  Completer<void>? takeGate;

  /// Completes when a take begins.
  final takeBegun = Completer<void>();

  @override
  Future<InstalledPack> adoptPeopleModel(
    InstalledPack pack,
    SpeciesPackManifest manifest,
    File zip,
  ) async {
    if (!takeBegun.isCompleted) takeBegun.complete();
    await takeGate?.future;
    taken.add(p.basename(zip.path));
    takenWith.add((pack.manifest, manifest));
    return current = InstalledPack(
      manifest: manifest,
      directory: pack.directory,
      detectorPaths: pack.detectorPaths,
      classifierPath: pack.classifierPath,
      peopleDetectorPath: '/pack/detector-people/detector-people.mlpackage',
    );
  }

  var size = 123;

  /// Set to make reading the pack's size fail.
  Object? sizeFailure;

  @override
  Future<int> sizeBytes() async {
    if (sizeFailure != null) throw sizeFailure!;
    return size;
  }

  /// A model zip already in the pack folder, from an unpack that failed.
  File? leftOver;

  @override
  File? peopleModelInPack(InstalledPack pack, SpeciesPackManifest manifest) =>
      leftOver;
}

class _Service extends RecordingIdentificationService {
  var packChanges = 0;

  /// Holds each change, as an analysis under way does, until completed.
  Completer<void>? gate;

  /// Completed by the next change asked for once set: a take's download,
  /// if any, is over by then. Set after the pack check, which adopts a
  /// republish through a change of its own.
  Completer<void>? changeBegun;

  @override
  Future<T> changePack<T>(Future<T> Function() change) async {
    packChanges++;
    final begun = changeBegun;
    if (begun != null && !begun.isCompleted) begun.complete();
    await gate?.future;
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

    service.packChanges = 0;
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

  test('a second tap before the first download begins starts none', () async {
    await offer();
    downloader.gate = Completer<void>();
    final controller = container.read(diverModelControllerProvider.notifier);

    // Both taps land before the first has read the installed pack.
    final first = controller.download();
    final second = controller.download();
    await Future<void>.delayed(Duration.zero);
    downloader.gate!.complete();
    await Future.wait([first, second]);

    expect(downloader.started, 1);
    expect(store.taken, ['people.download']);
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

  test('a republish taken during the download is not undone', () async {
    await offer();
    downloader.gate = Completer<void>();
    final done = container
        .read(diverModelControllerProvider.notifier)
        .download();
    await Future<void>.delayed(Duration.zero);
    client.manifest = _withPeopleRecredited;
    await container.read(speciesPackControllerProvider.notifier).refresh();

    downloader.gate!.complete();
    await done;

    final (installedManifest, publishedManifest) = store.takenWith.single;
    expect(installedManifest, _withPeopleRecredited);
    expect(publishedManifest, _withPeopleRecredited);
  });

  test('a check that cannot read the manifest during the download still '
      'takes the model', () async {
    await offer();
    downloader.gate = Completer<void>();
    final done = container
        .read(diverModelControllerProvider.notifier)
        .download();
    await Future<void>.delayed(Duration.zero);
    // The page comes back and its check times out against the busy link.
    client.failure = const PackDownloadException(
      PackDownloadFailure.network,
      'timeout',
    );
    await container.read(speciesPackControllerProvider.notifier).refresh();
    expect(
      container.read(speciesPackControllerProvider.notifier).published,
      isNull,
    );

    downloader.gate!.complete();
    await done;

    expect(store.taken, ['people.download']);
  });

  test('the pack\'s size shown follows the model taken', () async {
    await offer();
    store.size = 50000123;

    await container.read(diverModelControllerProvider.notifier).download();
    await Future<void>.delayed(Duration.zero);

    final shown = container.read(speciesPackControllerProvider);
    expect((shown as PackInstalled).bytes, 50000123);
  });

  test('a size that cannot be read after the take is no failure', () async {
    await offer();
    store.sizeFailure = const FileSystemException('cannot walk the pack');
    final seen = <DiverModelState>[];
    final sub = container.listen(
      diverModelControllerProvider,
      (_, next) => seen.add(next),
    );
    addTearDown(sub.close);

    await container.read(diverModelControllerProvider.notifier).download();
    await container.read(installedSpeciesPackProvider.future);

    expect(store.taken, ['people.download']);
    // Never shown as failed, not even for a moment.
    expect(seen.whereType<DiverModelFailed>(), isEmpty);
  });

  test('an unexpected error fails the download and never sticks', () async {
    await offer();
    downloader.failure = StateError('something else broke');

    await container.read(diverModelControllerProvider.notifier).download();
    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelFailed>(),
    );

    downloader.failure = null;
    await container.read(diverModelControllerProvider.notifier).download();
    expect(store.taken, ['people.download']);
  });

  test('a model zip already in the pack is taken without a download', () async {
    await offer();
    final left = File(p.join(root.path, 'detector-people.coreml.zip'))
      ..writeAsStringSync('x');
    store.leftOver = left;

    await container.read(diverModelControllerProvider.notifier).download();

    expect(downloader.downloaded, isEmpty);
    expect(store.taken, ['detector-people.coreml.zip']);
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

  test('Cancel while the take waits for analysis takes nothing', () async {
    await offer();
    service.gate = Completer<void>();
    final begun = service.changeBegun = Completer<void>();
    final notifier = container.read(diverModelControllerProvider.notifier);

    final done = notifier.download();
    // Waited on, not pumped for: the fake download writes a real file,
    // which a fixed number of event loop turns may not outlast.
    await begun.future;
    // The transfer is over; the take waits for the photo being analysed.
    expect(downloader.downloaded, ['detector-people.coreml.zip']);
    notifier.cancel();
    service.gate!.complete();
    await done;

    expect(store.taken, isEmpty);
    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelOffered>(),
    );
  });

  test('Cancel before a model zip already in the pack is taken', () async {
    await offer();
    store.leftOver = File(p.join(root.path, 'people.download'))
      ..writeAsStringSync('x');
    service.gate = Completer<void>();
    final notifier = container.read(diverModelControllerProvider.notifier);

    final done = notifier.download();
    await pumpEventQueue();
    notifier.cancel();
    service.gate!.complete();
    await done;

    expect(store.taken, isEmpty);
    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelOffered>(),
    );
  });

  test('once the take begins it shows installing, with no Cancel', () async {
    await offer();
    store.takeGate = Completer<void>();
    final notifier = container.read(diverModelControllerProvider.notifier);

    final done = notifier.download();
    // The download writes a real file first, which an event queue pump
    // does not wait out.
    await store.takeBegun.future;

    expect(
      container.read(diverModelControllerProvider),
      isA<DiverModelInstalling>(),
    );
    notifier.cancel();
    store.takeGate!.complete();
    await done;
    expect(store.taken, ['people.download']);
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
