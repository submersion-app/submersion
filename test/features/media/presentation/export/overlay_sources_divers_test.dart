import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';
import 'package:submersion/features/media/presentation/export/overlay_sources.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/video_diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../species_id/domain/manifest_fixture.dart';

const _box = IdentificationBox(x: 0.1, y: 0.2, width: 0.3, height: 0.5);

MediaItem _item(String id, MediaType type) => MediaItem(
  id: id,
  mediaType: type,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  width: 1600,
  height: 900,
  durationSeconds: type == MediaType.video ? 10 : null,
);

/// Sam's saved tag on the diver at [_box], at [atMs] of a video.
MediaPersonChip _sam(String mediaId, {int? atMs}) => MediaPersonChip(
  tag: MediaPersonTag(
    id: 'tag-$mediaId',
    mediaId: mediaId,
    buddyId: 'sam',
    box: const FaceBox(x: 0.1, y: 0.2, width: 0.3, height: 0.5),
    videoPosition: atMs == null ? null : Duration(milliseconds: atMs),
    createdAt: DateTime.utc(2026, 12, 24),
    updatedAt: DateTime.utc(2026, 12, 24),
  ),
  buddyName: 'Sam',
);

final _track = DiverTrack(
  id: 'track',
  mediaId: 'v1',
  startMs: 1000,
  endMs: 3000,
  score: 0.8,
  path: [
    for (var ms = 1000; ms <= 3000; ms += 250) TrackSample(ms: ms, box: _box),
  ],
);

InstalledPack _pack({required bool people}) => InstalledPack(
  manifest: SpeciesPackManifest.parse(
    manifestV2Json((m) => addPeopleDetector(m)),
  ),
  directory: '/pack',
  detectorPaths: const ['/pack/det'],
  classifierPath: '/pack/clf',
  peopleDetectorPath: people ? '/pack/people' : null,
);

/// readOverlaySources reads an item's named divers from its saved people
/// tags, by the viewers' rules (issue #5887).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    marineLifeLabelsShown = true;
    diverDetectionEnabled = true;
  });
  tearDown(() async {
    resetMarineLifeIdEnabled();
    resetDiverDetectionEnabled();
    await tearDownTestDatabase();
  });

  Future<OverlaySources> read(
    WidgetTester tester,
    MediaItem item, {
    bool people = true,
    void Function()? onTracksRead,
  }) async {
    final overrides = await getBaseOverrides();
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides.cast<Override>(),
          installedSpeciesPackProvider.overrideWith(
            (ref) async => _pack(people: people),
          ),
          mediaPeopleChipsProvider.overrideWith(
            (ref, id) async => [_sam(id, atMs: item.isVideo ? 2000 : null)],
          ),
          videoDiverTracksProvider.overrideWith((ref, id) async {
            onTracksRead?.call();
            return [_track];
          }),
          diverMarksProvider.overrideWith(
            (ref, id) async => const [DetectedBox(box: _box, score: 0.9)],
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    final l10n = lookupAppLocalizations(const Locale('en'));
    final result = await tester.runAsync(
      () => readOverlaySources(captured, item, l10n, withFace: false),
    );
    return result!;
  }

  testWidgets('a photo\'s diver a saved tag names', (tester) async {
    final sources = await read(tester, _item('p1', MediaType.photo));
    expect(sources.diverMarks.single.name, 'Sam');
    expect(sources.diverReason, isNull);
  });

  testWidgets('a video\'s track a saved tag names', (tester) async {
    final sources = await read(tester, _item('v1', MediaType.video));
    expect(sources.diverTracks.single.trackId, 'track');
    expect(sources.diverTracks.single.nameAt(2000), 'Sam');
  });

  testWidgets('with diver finding off, none, and the reason', (tester) async {
    diverDetectionEnabled = false;
    final sources = await read(tester, _item('p1', MediaType.photo));
    expect(sources.namedDiverCount, 0);
    expect(sources.diverReason, LayerUnavailable.noNamedDivers);
  });

  testWidgets('with marine life labels hidden, none', (tester) async {
    marineLifeLabelsShown = false;
    final sources = await read(tester, _item('p1', MediaType.photo));
    expect(sources.namedDiverCount, 0);
  });

  testWidgets('a video with no diver model installed: its tracks are not '
      'read; a photo keeps its names', (tester) async {
    var tracksRead = false;
    final video = await read(
      tester,
      _item('v1', MediaType.video),
      people: false,
      onTracksRead: () => tracksRead = true,
    );
    expect(video.namedDiverCount, 0);
    expect(tracksRead, isFalse);
    final photo = await read(
      tester,
      _item('p1', MediaType.photo),
      people: false,
    );
    expect(photo.diverMarks, hasLength(1));
  });
}
