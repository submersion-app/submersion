import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_cover_folder_plan.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_folder_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/media_file_types.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';

Species _species(String id, String scientificName) => Species(
  id: id,
  commonName: id,
  scientificName: scientificName,
  category: SpeciesCategory.fish,
  isBuiltIn: true,
);

/// Records the covers it was asked to set.
class _Adopter extends Fake implements SpeciesCoverAdopter {
  final calls = <(String, String, String)>[];

  /// The cover each species was said to have.
  final replaced = <String, SpeciesCover?>{};
  final failing = <String>{};

  /// Holds the next cover open until completed.
  Completer<void>? gate;

  @override
  Future<String> adoptFile({
    required String diverId,
    required String speciesId,
    required String path,
    required SpeciesCover? replacing,
  }) async {
    calls.add((diverId, speciesId, path));
    replaced[speciesId] = replacing;
    await gate?.future;
    if (failing.contains(path)) throw FileSystemException('gone', path);
    return 'media-$speciesId';
  }
}

/// Scanning a folder and setting its covers (issue #5694).
void main() {
  late _Adopter adopter;
  late MockCurrentDiverIdNotifier diver;
  late Future<List<String>> Function(String) scan;
  late Map<String, SpeciesCover> covers;
  final octopus = p.join('pics', 'Octopus vulgaris.jpg');
  final octopus2 = p.join('pics', 'Octopus vulgaris b.jpg');
  final eel = p.join('pics', 'Rhinomuraena quaesita.jpg');

  setUp(() async {
    adopter = _Adopter();
    diver = MockCurrentDiverIdNotifier();
    await diver.setCurrentDiver('d1');
    scan = (_) async => [octopus, octopus2, eel];
    covers = const {};
  });

  ProviderContainer container() {
    final result = ProviderContainer(
      overrides: [
        currentDiverIdProvider.overrideWith((ref) => diver),
        folderPhotoScannerProvider.overrideWithValue((path) => scan(path)),
        speciesCoverAdopterProvider.overrideWithValue(adopter),
        allSpeciesProvider.overrideWith(
          (ref) async => [
            _species('octopus', 'Octopus vulgaris'),
            _species('eel', 'Rhinomuraena quaesita'),
          ],
        ),
        speciesPicturesProvider.overrideWith(
          (ref) async => const <String, SpeciesPicture>{},
        ),
        speciesPicturesCompleteProvider.overrideWith((ref) async => true),
        speciesCoversProvider.overrideWith((ref) async => covers),
      ],
    );
    addTearDown(result.dispose);
    return result;
  }

  final provider = speciesCoverFolderProvider('pics');

  /// Keeps the review alive, as its page does, and waits for the scan.
  Future<(SpeciesCoverFolderNotifier, ProviderSubscription<Object?>)> open(
    ProviderContainer c,
  ) async {
    final sub = c.listen(provider, (_, _) {});
    await c.read(provider.future);
    return (c.read(provider.notifier), sub);
  }

  FolderCoverPlan planOf(ProviderContainer c) =>
      (c.read(provider).requireValue as FolderCoverReview).plan;

  test('a scan lists the matches and writes nothing', () async {
    final c = container();
    await open(c);
    expect(planOf(c).ready, hasLength(2));
    expect(planOf(c).tickedCount, 2);
    expect(adopter.calls, isEmpty);
  });

  test('videos are left out', () async {
    scan = (_) async => [eel, p.join('pics', 'Octopus vulgaris.MOV')];
    final c = container();
    await open(c);
    expect([for (final r in planOf(c).ready) r.species.id], ['eel']);
    expect(planOf(c).unmatched, isEmpty);
    expect(planOf(c).photoCount, 1);
  });

  test('only ticked rows are set, each with its chosen file', () async {
    final c = container();
    final (notifier, _) = await open(c);
    notifier.toggle('eel');
    notifier.choose('octopus', octopus2);
    await notifier.apply();

    expect(adopter.calls, [('d1', 'octopus', octopus2)]);
    final done = c.read(provider).requireValue as FolderCoverDone;
    expect(done.count, 1);
    expect(done.failures, isEmpty);
  });

  // So that one a sync brings while the list is open is not lost.
  test('each cover replaces only the one there was at the reading', () async {
    const old = SpeciesCover(speciesId: 'eel', mediaId: 'old');
    covers = {'eel': old};
    final c = container();
    final (notifier, _) = await open(c);
    covers = {
      'octopus': const SpeciesCover(speciesId: 'octopus', mediaId: 'x'),
    };
    c.invalidate(speciesCoversProvider);
    await notifier.apply();
    expect(adopter.replaced, {'octopus': null, 'eel': old});
  });

  test('a whole section is ticked and unticked', () async {
    final c = container();
    final (notifier, _) = await open(c);
    notifier.toggleSection(covered: false, ticked: false);
    expect(planOf(c).tickedCount, 0);
    notifier.toggleSection(covered: false, ticked: true);
    expect(planOf(c).tickedCount, 2);
  });

  test('a file that fails is named, and the rest are set', () async {
    adopter.failing.add(octopus);
    final c = container();
    final (notifier, _) = await open(c);
    notifier.choose('octopus', octopus);
    await notifier.apply();

    final done = c.read(provider).requireValue as FolderCoverDone;
    expect(done.count, 1);
    expect(done.failures.keys, [octopus]);
    expect(done.failures[octopus], isA<FileSystemException>());
    expect([for (final call in adopter.calls) call.$2], ['octopus', 'eel']);
  });

  test('progress counts the covers done', () async {
    adopter.gate = Completer<void>();
    final c = container();
    final (notifier, _) = await open(c);
    final running = notifier.apply();
    await Future<void>.delayed(Duration.zero);
    final setting = c.read(provider).requireValue as FolderCoverSetting;
    expect((setting.done, setting.total), (0, 2));
    // A second press while running starts nothing.
    await notifier.apply();
    adopter.gate!.complete();
    await running;
    expect(adopter.calls, hasLength(2));
  });

  test('a folder with more files than one scan reads says so', () async {
    final c = container();
    await open(c);
    FolderCoverReview review() =>
        c.read(provider).requireValue as FolderCoverReview;
    expect(review().partial, isFalse);

    scan = (_) async => [
      octopus,
      for (var i = 1; i < maxScannedMediaFiles; i++) p.join('pics', '$i.jpg'),
    ];
    c.invalidate(provider);
    await c.read(provider.future);
    expect(review().partial, isTrue);
    // Still so once the diver changed something.
    c.read(provider.notifier).toggle('octopus');
    expect(planOf(c).tickedCount, 0);
    expect(review().partial, isTrue);
  });

  test('a folder that cannot be read says so', () async {
    scan = (path) async => throw FileSystemException('denied', path);
    final c = container();
    await open(c);
    expect(c.read(provider).requireValue, isA<FolderCoverUnreadable>());
  });

  test('covers go to the diver the review was made for', () async {
    final c = container();
    final (notifier, _) = await open(c);
    await diver.setCurrentDiver('someone-else');
    await notifier.apply();
    expect({for (final call in adopter.calls) call.$1}, {'d1'});
  });

  test('leaving stops after the current cover', () async {
    adopter.gate = Completer<void>();
    final c = container();
    final (notifier, sub) = await open(c);
    final running = notifier.apply();
    await Future<void>.delayed(Duration.zero);
    sub.close();
    await c.pump();
    adopter.gate!.complete();
    await running;
    expect(adopter.calls, hasLength(1));
  });

  test('with no current diver it fails and writes nothing', () async {
    await diver.clearCurrentDiver();
    final c = container();
    c.listen(provider, (_, _) {});
    await expectLater(c.read(provider.future), throwsStateError);
    expect(adopter.calls, isEmpty);
  });

  // The Species page behind this one holds the pictures, but is off screen,
  // so they are not kept up to date between two readings.
  test('a species given a picture since the last reading has one', () async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    await insertTestDiver('d1');
    await insertTestSpecies(id: 'octopus', name: 'Common Octopus');
    await SpeciesRepository().updateSpecies(
      _species('octopus', 'Octopus vulgaris'),
    );
    scan = (_) async => [octopus];
    final c = ProviderContainer(
      overrides: [
        currentDiverIdProvider.overrideWith((ref) => diver),
        folderPhotoScannerProvider.overrideWithValue((path) => scan(path)),
      ],
    );
    addTearDown(c.dispose);
    final behind = [
      c.listen(speciesPicturesProvider, (_, _) {}),
      c.listen(speciesPicturesCompleteProvider, (_, _) {}),
    ];
    await c.read(speciesPicturesProvider.future);
    await c.read(speciesPicturesCompleteProvider.future);
    for (final sub in behind) {
      sub.pause();
    }
    await open(c);
    expect(planOf(c).ready.single.ticked, isTrue);

    final at = DateTime.utc(2024, 3, 14);
    final media = await MediaRepository().createMedia(
      MediaItem(
        id: '',
        filePath: octopus,
        mediaType: MediaType.photo,
        retainInLibrary: true,
        takenAt: at,
        createdAt: at,
        updatedAt: at,
      ),
    );
    await MediaSpeciesRepository().addTag(
      mediaId: media.id,
      speciesId: 'octopus',
    );
    await SpeciesCoverRepository().setCover(
      diverId: 'd1',
      speciesId: 'octopus',
      mediaId: media.id,
    );
    await pumpEventQueue();
    c.invalidate(provider);
    await c.read(provider.future);

    expect(planOf(c).ready, isEmpty);
    expect(planOf(c).covered.single.ticked, isFalse);
  });

  group('the app scanner', () {
    late Directory folder;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('cover_scan_');
    });
    tearDown(() async {
      if (folder.existsSync()) await folder.delete(recursive: true);
    });

    test('lists the photos in a folder', () async {
      final photo = p.join(folder.path, 'a.jpg');
      File(photo).writeAsBytesSync([1]);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(await c.read(folderPhotoScannerProvider)(folder.path), [photo]);
    });

    test('a folder that is gone is an error, not an empty one', () async {
      await folder.delete();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await expectLater(
        c.read(folderPhotoScannerProvider)(folder.path),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}
