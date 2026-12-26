import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_detail_page.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_hero.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

import '../widgets/species_picture_test_support.dart';
import 'species_detail_page_unlock_harness.dart';

/// Records cover writes instead of touching a database.
class _Covers extends SpeciesCoverRepository {
  final calls = <Object>[];

  @override
  Future<Map<String, SpeciesCover>> coversFor(String diverId) async => {};

  @override
  Future<void> setCover({
    required String diverId,
    required String speciesId,
    required String mediaId,
    String? identificationId,
  }) async => calls.add(('set', diverId, speciesId, mediaId, identificationId));

  @override
  Future<void> clearCover({
    required String diverId,
    required String speciesId,
  }) async => calls.add(('clear', diverId, speciesId));
}

/// Records the pictures it was asked to adopt, and the uploads queued.
class _Adopter extends Fake implements SpeciesCoverAdopter {
  final adopted = <String>[];
  final tiles = <Object>[];
  final queued = <String>[];

  @override
  MediaItem previewOf(AssetInfo asset) => testPhoto('preview-${asset.id}');

  @override
  Future<void> useTile({
    required String diverId,
    required String speciesId,
    required String mediaId,
    String? identificationId,
    bool queueUpload = true,
  }) async {
    tiles.add((diverId, speciesId, mediaId, identificationId));
    if (queueUpload) queued.add(mediaId);
  }

  @override
  Future<String> adopt({
    required String diverId,
    required String speciesId,
    required AssetInfo asset,
    bool queueUpload = true,
  }) async {
    adopted.add(asset.id);
    if (queueUpload) queued.add('new');
    return 'new';
  }

  /// Holds the upload check, which the page awaits after the commit.
  Completer<void>? queueGate;

  @override
  Future<void> queueIfNewlyEligible(String mediaId) async {
    await queueGate?.future;
    queued.add(mediaId);
  }
}

AssetInfo _asset(String id, {bool video = false}) => AssetInfo(
  id: id,
  type: video ? AssetType.video : AssetType.image,
  createDateTime: DateTime(2020),
  width: 10,
  height: 10,
);

/// Change cover on the species page hero (issue #5771).
void main() {
  final l = AppLocalizationsEn();
  late _Covers covers;
  late _Adopter adopter;

  /// The picture the stored covers give, which a test changes as a
  /// committed write would.
  late SpeciesPicture storedPicture;

  /// The stored cover row, which a test changes as a committed write would.
  SpeciesCover? storedCover;

  late SpeciesPageHarness harness;

  /// How often the page built the cover adopter.
  late int adopterBuilds;

  Future<void> pump(
    WidgetTester tester, {
    SpeciesCover? cover,
    SpeciesPicture picture = const NoPicture(),
    List<AssetInfo>? picks,
    DeviceCapabilities? capabilities,
    Size size = const Size(600, 1200),
    Locale locale = const Locale('en'),
    Future<List<MediaItem>>? mediaLater,
    bool openUnlocked = true,
    List<SpeciesCrop> crops = const [],
    MediaItem? newestPhoto,
  }) async {
    covers = _Covers();
    adopter = _Adopter();
    adopterBuilds = 0;
    storedPicture = picture;
    storedCover = cover;
    harness = await pumpSpeciesPage(
      tester,
      size: size,
      locale: locale,
      speciesMedia: [testPhoto('dark'), testPhoto('good')],
      speciesMediaLater: mediaLater,
      openUnlocked: openUnlocked,
      extra: [
        speciesCoverRepositoryProvider.overrideWithValue(covers),
        speciesCoverAdopterProvider.overrideWith((ref) {
          adopterBuilds++;
          return adopter;
        }),
        speciesCoverPickerProvider.overrideWithValue((context) async => picks),
        speciesCoversProvider.overrideWith(
          (ref) async => {'manta': ?storedCover},
        ),
        speciesPicturesProvider.overrideWith(
          (ref) async => {'manta': storedPicture},
        ),
        speciesCropsProvider('manta').overrideWith((ref) async => crops),
        if (newestPhoto != null) ...[
          speciesBestCropsProvider.overrideWith((ref) async => const {}),
          speciesCoverMediaProvider.overrideWith(
            (ref) async => {'manta': newestPhoto},
          ),
        ],
        if (capabilities != null)
          deviceCapabilitiesProvider.overrideWithValue(capabilities),
      ],
    );
    await ProviderScope.containerOf(
      tester.element(find.byType(SpeciesDetailPage)),
    ).read(currentDiverIdProvider.notifier).setCurrentDiver('d1');
    await tester.pumpAndSettle();
  }

  final chip = find.byKey(const ValueKey('species_change_cover'));

  Future<void> choose(WidgetTester tester, Finder target) async {
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  Future<void> cancel(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_cancel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.forms_discard_discard).last);
    await tester.pumpAndSettle();
  }

  SpeciesPicture heroPicture(WidgetTester tester) =>
      tester.widget<SpeciesHero>(find.byType(SpeciesHero)).picture;

  testWidgets('no chip on a locked page (issue #5916)', (tester) async {
    await pump(tester, openUnlocked: false);
    expect(chip, findsNothing);
  });

  testWidgets('the chip shows on an unlocked page and opens the sheet', (
    tester,
  ) async {
    await pump(tester);
    expect(chip, findsOneWidget);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Choose a cover'), findsOneWidget);
  });

  testWidgets('the sheet waits for pictures still loading', (tester) async {
    final media = Completer<List<MediaItem>>();
    await pump(tester, mediaLater: media.future);
    await tester.tap(chip);
    await tester.pump();
    media.complete([testPhoto('good')]);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
      findsOneWidget,
    );
  });

  testWidgets('a chosen tile shows at once and is written at Save, its '
      'upload queued after (issue #5916)', (tester) async {
    await pump(tester);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));
    expect(adopter.tiles, isEmpty);

    await save(tester);
    expect(adopter.tiles, [('d1', 'manta', 'good', null)]);
    expect(adopter.queued, ['good']);
    expect(covers.calls, isEmpty);
  });

  testWidgets('after Save the hero shows the new cover, not the old one '
      'while the pictures reload', (tester) async {
    await pump(tester);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    // What the save's commit makes the stored pictures give.
    storedPicture = PhotoPicture(testPhoto('good'));

    await save(tester);
    expect(find.text(l.forms_save), findsNothing, reason: 'locked again');
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));
  });

  /// Reloads the stored pictures with [picture], as a change notice would.
  Future<void> reloadPictures(
    WidgetTester tester,
    SpeciesPicture picture,
  ) async {
    storedPicture = picture;
    ProviderScope.containerOf(
      tester.element(find.byType(SpeciesDetailPage)),
    ).invalidate(speciesPicturesProvider);
    await tester.pumpAndSettle();
  }

  testWidgets('the saved cover outlasts a reload that does not show it yet, '
      'and gives way once one does', (tester) async {
    await pump(tester, picture: PhotoPicture(testPhoto('dark')));
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    await save(tester);
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));

    // A stale or partial reload still gives the old picture.
    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));

    // The reload that shows the saved cover confirms it...
    await reloadPictures(tester, PhotoPicture(testPhoto('good')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));
    // ...after which the stored pictures alone decide.
    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  /// [reloadPictures] while a save runs, whose spinner never settles.
  Future<void> reloadPicturesWhileSaving(
    WidgetTester tester,
    SpeciesPicture picture,
  ) async {
    storedPicture = picture;
    ProviderScope.containerOf(
      tester.element(find.byType(SpeciesDetailPage)),
    ).invalidate(speciesPicturesProvider);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('a reload that lands while the save finishes leaves no saved '
      'cover behind', (tester) async {
    await pump(tester, picture: PhotoPicture(testPhoto('dark')));
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    final gate = adopter.queueGate = Completer<void>();
    await tester.tap(find.text(l.forms_save));
    await tester.pump();
    // The commit's change notice reloads the pictures before the page has
    // finished its own save.
    await reloadPicturesWhileSaving(tester, PhotoPicture(testPhoto('good')));
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text(l.forms_save), findsNothing, reason: 'locked again');

    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  testWidgets('pictures that show the saved cover by the end of the save '
      'leave no saved cover behind', (tester) async {
    await pump(tester, picture: PhotoPicture(testPhoto('dark')));
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    final gate = harness.save.gate = Completer<void>();
    await tester.tap(find.text(l.forms_save));
    await tester.pump();
    await reloadPicturesWhileSaving(tester, PhotoPicture(testPhoto('good')));
    gate.complete();
    await tester.pumpAndSettle();

    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  testWidgets('a newer cover written elsewhere replaces the saved one', (
    tester,
  ) async {
    await pump(tester, picture: PhotoPicture(testPhoto('dark')));
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    await save(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SpeciesDetailPage)),
    );

    // The covers show the save's row while the pictures lag behind.
    storedCover = const SpeciesCover(speciesId: 'manta', mediaId: 'good');
    container.invalidate(speciesCoversProvider);
    await tester.pumpAndSettle();
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));

    // Another device's cover arrives by sync.
    storedCover = const SpeciesCover(speciesId: 'manta', mediaId: 'dark');
    container.invalidate(speciesCoversProvider);
    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  testWidgets('after a switch of diver the hero shows the stored picture, '
      'not the cover the last diver saved', (tester) async {
    await pump(tester, picture: PhotoPicture(testPhoto('dark')));
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    await save(tester);
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));

    await ProviderScope.containerOf(
      tester.element(find.byType(SpeciesDetailPage)),
    ).read(currentDiverIdProvider.notifier).setCurrentDiver('d2');
    await tester.pumpAndSettle();
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  testWidgets('a saved crop cover is confirmed by a reload showing that crop', (
    tester,
  ) async {
    final crop = testCrop('i1', mediaId: 'good');
    await pump(tester, crops: [crop]);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_i1')),
    );
    await save(tester);
    await reloadPictures(tester, PhotoPicture(testPhoto('good')));
    expect(heroPicture(tester), CropPicture(crop), reason: 'not that crop');

    await reloadPictures(tester, CropPicture(crop));
    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  testWidgets('a cover from outside is confirmed by a reload showing the '
      'media its save adopted', (tester) async {
    await pump(tester, picks: [_asset('a1')]);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_outside')),
    );
    await save(tester);
    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('preview-a1')));

    await reloadPictures(tester, PhotoPicture(testPhoto('new')));
    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));
  });

  testWidgets('a cleared cover is confirmed by a reload showing the app\'s '
      'own pick', (tester) async {
    await pump(
      tester,
      cover: const SpeciesCover(speciesId: 'manta', mediaId: 'good'),
      picture: PhotoPicture(testPhoto('good')),
      newestPhoto: testPhoto('dark'),
    );
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_automatic')),
    );
    await save(tester);
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));

    // Still the old cover: the clear has not reached the pictures yet.
    await reloadPictures(tester, PhotoPicture(testPhoto('good')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('dark')));

    await reloadPictures(tester, PhotoPicture(testPhoto('dark')));
    await reloadPictures(tester, PhotoPicture(testPhoto('good')));
    expect(heroPicture(tester), PhotoPicture(testPhoto('good')));
  });

  testWidgets('a sitting that ends while the sheet loads opens no sheet', (
    tester,
  ) async {
    final media = Completer<List<MediaItem>>();
    await pump(tester, mediaLater: media.future);
    await tester.tap(chip);
    await tester.pump();
    await tester.tap(find.text(l.forms_cancel));
    await tester.pumpAndSettle();
    expect(find.text(l.forms_save), findsNothing, reason: 'locked again');

    media.complete([testPhoto('good')]);
    await tester.pumpAndSettle();
    expect(find.text('Choose a cover'), findsNothing);
  });

  testWidgets('a held crop shows that crop on the hero', (tester) async {
    final crop = testCrop('i1', mediaId: 'good');
    await pump(tester, crops: [crop]);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_i1')),
    );

    expect(heroPicture(tester), CropPicture(crop));
    await save(tester);
    expect(adopter.tiles, [('d1', 'manta', 'good', 'i1')]);
  });

  testWidgets('the cover is written for the diver active at Save', (
    tester,
  ) async {
    await pump(tester);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    await ProviderScope.containerOf(
      tester.element(find.byType(SpeciesDetailPage)),
    ).read(currentDiverIdProvider.notifier).setCurrentDiver('d2');
    await tester.pumpAndSettle();

    await save(tester);
    expect(adopter.tiles, [('d2', 'manta', 'good', null)]);
  });

  testWidgets('while a save runs the cover can be neither changed nor '
      'offered', (tester) async {
    await pump(tester);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    final gate = harness.save.gate = Completer<void>();
    await tester.tap(find.text(l.forms_save));
    await tester.pump();

    expect(chip, findsNothing);
    await tester.longPress(find.byKey(const ValueKey('species_strip_dark')));
    await tester.pump();
    expect(find.text('Use as cover'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a save with no cover held builds no cover adopter', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(
      find.byTooltip(
        l.recordEdit_editCardTooltip(
          l.marineLife_speciesDetail_descriptionTitle,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Huge');
    await tester.pumpAndSettle();
    await save(tester);

    expect(harness.save.calls, hasLength(1));
    expect(adopterBuilds, 0);
  });

  testWidgets('Cancel drops a chosen cover (issue #5916)', (tester) async {
    await pump(tester);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    await cancel(tester);

    expect(adopter.tiles, isEmpty);
    expect(adopter.queued, isEmpty);
    expect(heroPicture(tester), const NoPicture());
  });

  testWidgets('Let the app choose clears the cover at Save', (tester) async {
    await pump(
      tester,
      cover: const SpeciesCover(speciesId: 'manta', mediaId: 'good'),
    );
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_automatic')),
    );
    expect(covers.calls, isEmpty);

    await save(tester);
    expect(covers.calls, [('clear', 'd1', 'manta')]);
    expect(adopter.queued, isEmpty);
  });

  testWidgets('From your photos or files holds the first photo picked, '
      'shown at once and adopted at Save', (tester) async {
    await pump(
      tester,
      picks: [_asset('clip', video: true), _asset('a1'), _asset('a2')],
    );
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_outside')),
    );
    expect(heroPicture(tester), PhotoPicture(testPhoto('preview-a1')));
    expect(adopter.adopted, isEmpty);

    await save(tester);
    expect(adopter.adopted, ['a1']);
    expect(adopter.queued, ['new']);
  });

  testWidgets('the sheet marks the held cover, not the stored one', (
    tester,
  ) async {
    await pump(
      tester,
      cover: const SpeciesCover(speciesId: 'manta', mediaId: 'dark'),
    );
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
    );
    await tester.tap(chip);
    await tester.pumpAndSettle();

    final tiles = tester
        .widgetList<Widget>(
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'species_cover_sheet_tile_',
                ),
          ),
        )
        .map((w) => (w.key! as ValueKey<String>).value)
        .toList();
    expect(tiles.first, 'species_cover_sheet_tile_good');
  });

  testWidgets('a pick of only videos says a cover must be a photo', (
    tester,
  ) async {
    await pump(tester, picks: [_asset('clip', video: true)]);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_outside')),
    );
    expect(adopter.adopted, isEmpty);
    expect(find.text("Pick a photo: a video can't be a cover"), findsOneWidget);
  });

  testWidgets('a cancelled pick changes nothing', (tester) async {
    await pump(tester);
    await choose(
      tester,
      find.byKey(const ValueKey('species_cover_sheet_outside')),
    );
    expect(adopter.adopted, isEmpty);
    expect(covers.calls, isEmpty);
  });

  testWidgets('no picture: the chip still shows beside Find photos', (
    tester,
  ) async {
    await pump(tester);
    expect(chip, findsOneWidget);
    expect(find.byKey(const ValueKey('species_find_photos')), findsOneWidget);
  });

  testWidgets('a dismissed sheet changes nothing', (tester) async {
    await pump(tester);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Choose a cover'), findsNothing);
    expect(covers.calls, isEmpty);
  });

  testWidgets('in a browser the sheet offers no outside pick', (tester) async {
    // A browser links no new media (issue #4121).
    await pump(tester, capabilities: DeviceCapabilities.web);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('species_cover_sheet_outside')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('species_cover_sheet_tile_good')),
      findsOneWidget,
    );
  });

  testWidgets('the strip menu holds the cover through the same path', (
    tester,
  ) async {
    await pump(tester);
    await tester.longPress(find.byKey(const ValueKey('species_strip_good')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use as cover'));
    await tester.pumpAndSettle();
    expect(adopter.tiles, isEmpty);

    await save(tester);
    expect(adopter.tiles, [('d1', 'manta', 'good', null)]);
    expect(covers.calls, isEmpty);
  });

  testWidgets('the strip menu Remove cover clears the cover at Save', (
    tester,
  ) async {
    await pump(
      tester,
      cover: const SpeciesCover(speciesId: 'manta', mediaId: 'good'),
    );
    await tester.longPress(find.byKey(const ValueKey('species_strip_good')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove cover'));
    await tester.pumpAndSettle();
    expect(covers.calls, isEmpty);

    await save(tester);
    expect(covers.calls, [('clear', 'd1', 'manta')]);
  });

  testWidgets('a locked page offers no cover menu on the strip (issue #5916)', (
    tester,
  ) async {
    await pump(tester, openUnlocked: false);
    await tester.longPress(find.byKey(const ValueKey('species_strip_good')));
    await tester.pumpAndSettle();
    expect(find.text('Use as cover'), findsNothing);
    expect(adopter.tiles, isEmpty);
    expect(covers.calls, isEmpty);
  });

  testWidgets('a long label at a large text size stays clear of the pencil', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, size: const Size(320, 900), locale: const Locale('fr'));

    expect(tester.takeException(), isNull);
    final chipRect = tester.getRect(chip);
    final pencil = tester.getRect(find.byType(RecordCardPencil).first);
    expect(chipRect.right, lessThanOrEqualTo(pencil.left));
    expect(
      chipRect.left,
      greaterThanOrEqualTo(tester.getRect(find.byType(SpeciesHero)).left),
    );
  });

  testWidgets('no chip on a new species', (tester) async {
    await pumpNewSpeciesPage(tester);
    expect(chip, findsNothing);
  });
}
