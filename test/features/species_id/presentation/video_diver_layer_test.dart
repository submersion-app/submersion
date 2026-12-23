import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/providers/media_diver_dismissal_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/video_diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/features/species_id/presentation/widgets/video_diver_layer.dart';
import 'package:submersion/features/media/presentation/widgets/people_tags/face_box_layer.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../data/media_identification_service_fixtures.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../../media/presentation/support/media_widget_harness.dart';

/// A diver followed from 1 s to 4 s, every 250 ms, drifting right by 0.01
/// a sample from [x].
DiverTrack _track(String id, {double x = 0.1}) => DiverTrack(
  id: id,
  mediaId: 'v1',
  startMs: 1000,
  endMs: 4000,
  score: 0.8,
  path: [
    for (var k = 0; k <= 12; k++)
      TrackSample(
        ms: 1000 + k * 250,
        box: IdentificationBox(
          x: x + k * 0.01,
          y: 0.2,
          width: 0.2,
          height: 0.5,
        ),
      ),
  ],
);

VideoPlayerValue _at(int ms, {bool playing = true}) => VideoPlayerValue(
  duration: const Duration(seconds: 10),
  size: const Size(400, 300),
  position: Duration(milliseconds: ms),
  isInitialized: true,
  isPlaying: playing,
);

/// Divers followed through a video (issue #5887): a dot on each unnamed
/// one, the name on each named one, playing or paused.
void main() {
  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
    marineLifeLabelsShown = true;
  });

  final item = testMediaItem(id: 'v1', mediaType: MediaType.video);
  Finder dot(String id) => find.byKey(ValueKey('video_diver_dot_$id'));

  EditSession<PhotoRecord> openSitting(List<MediaPersonChip> people) {
    final session = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [], people: people),
    );
    addTearDown(session.dispose);
    return session;
  }

  late ValueNotifier<VideoPlayerValue> playback;
  late List<(DiverTrack, IdentificationBox, Duration)> tapped;
  late int pauses;

  Future<void> pump(
    WidgetTester tester, {
    List<DiverTrack>? tracks,
    List<MediaPersonChip> chips = const [],
    List<DiverDismissal> dismissals = const [],
    int ms = 1000,
    bool diverModel = true,
  }) async {
    playback = ValueNotifier(_at(ms));
    addTearDown(playback.dispose);
    tapped = [];
    pauses = 0;
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          videoDiverTracksProvider(
            'v1',
          ).overrideWith((ref) async => tracks ?? [_track('a')]),
          diverDismissalsProvider('v1').overrideWith((ref) async => dismissals),
          mediaPeopleChipsProvider('v1').overrideWith((ref) async => chips),
          labelModeNotifierProvider.overrideWith(
            (ref) => LabelModeNotifier.unstored(LabelMode.names),
          ),
          installedSpeciesPackProvider.overrideWith(
            (ref) async => pack(people: true, peopleModel: diverModel).pack,
          ),
        ],
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: VideoDiverLayer(
              playback: playback,
              item: item,
              sitting: openSitting(chips),
              editable: true,
              onTapDot: (track, box, at) => tapped.add((track, box, at)),
              pause: () async {
                pauses++;
                playback.value = playback.value.copyWith(isPlaying: false);
              },
            ),
          ),
        ),
      ),
    );
    // The tracks, dismissals, tags and installed pack load in turn.
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  MediaPersonChip chip(String name, {required double x, required int atMs}) =>
      MediaPersonChip(
        tag: MediaPersonTag(
          id: 'tag-$name',
          mediaId: 'v1',
          buddyId: 'b-$name',
          box: FaceBox(x: x, y: 0.2, width: 0.2, height: 0.5),
          videoPosition: Duration(milliseconds: atMs),
          createdAt: DateTime.utc(2026, 12, 21),
          updatedAt: DateTime.utc(2026, 12, 21),
        ),
        buddyName: name,
      );

  testWidgets('dots follow while playing', (tester) async {
    await pump(tester);
    // At 1 s the diver's box is x 0.1 to 0.3, y 0.2 to 0.7.
    expect(tester.getCenter(dot('a')), const Offset(80, 135));

    playback.value = _at(2000);
    await tester.pump();
    final moved = tester.getCenter(dot('a'));
    expect(moved.dx, closeTo(96, 0.5));
    expect(moved.dy, 135);
  });

  testWidgets('a named track shows its name, not a dot', (tester) async {
    await pump(tester, chips: [chip('Alex', x: 0.14, atMs: 2000)]);

    expect(find.text('Alex'), findsOneWidget);
    expect(dot('a'), findsNothing);
  });

  testWidgets('a named diver gets a marker and a name pill, not a box', (
    tester,
  ) async {
    await pump(tester, chips: [chip('Alex', x: 0.14, atMs: 2000)]);

    expect(
      find.descendant(of: find.byType(TrackPill), matching: find.text('Alex')),
      findsOneWidget,
    );
    expect(find.byType(FaceBoxFrame), findsNothing);
    expect(find.byType(TrackLine), findsOneWidget);
    // The marker sits on the diver: the middle of its box at 1 s.
    final marker = find.byKey(const ValueKey('video_diver_marker_a'));
    expect(tester.getCenter(marker), const Offset(80, 135));
    // The pill sits above the diver, clear of its box.
    expect(tester.getCenter(find.byType(TrackPill)).dy, lessThan(60));
  });

  testWidgets('tapping a dot while playing pauses and opens the picker', (
    tester,
  ) async {
    await pump(tester, ms: 2000);

    await tester.tap(dot('a'));
    await tester.pump();

    expect(pauses, 1);
    expect(tapped, hasLength(1));
    final (track, box, at) = tapped.single;
    expect(track.id, 'a');
    expect(at, const Duration(milliseconds: 2000));
    expect(box.x, closeTo(0.14, 1e-6));
  });

  testWidgets('a tap still opens the picker when the pause lands past the '
      'track', (tester) async {
    await pump(tester, ms: 3900);
    final dotAt = tester.getCenter(dot('a'));
    // The player reports a position past the track's last sample once
    // paused, as it can lag or lead the frame shown.
    final layer = tester.widget<VideoDiverLayer>(find.byType(VideoDiverLayer));
    expect(layer.item.id, 'v1');
    playback.addListener(() {
      if (!playback.value.isPlaying &&
          playback.value.position != const Duration(milliseconds: 4200)) {
        playback.value = playback.value.copyWith(
          position: const Duration(milliseconds: 4200),
        );
      }
    });

    await tester.tapAt(dotAt);
    await tester.pump();

    expect(tapped, hasLength(1));
    expect(tapped.single.$2.x, closeTo(0.22, 0.02));
    // Named at the track's nearest moment, so the name follows the diver.
    final (track, box, at) = tapped.single;
    expect(at, const Duration(milliseconds: 4000));
    final named = tagsNamingTracks(
      [track],
      [
        MediaPersonTag(
          id: 't',
          mediaId: 'v1',
          buddyId: 'b',
          box: FaceBox(
            x: box.x,
            y: box.y,
            width: box.width,
            height: box.height,
          ),
          videoPosition: at,
          createdAt: DateTime.utc(2026, 12, 23),
          updatedAt: DateTime.utc(2026, 12, 23),
        ),
      ],
    );
    expect(named.keys, ['a']);
  });

  testWidgets('a dismissed track shows nothing', (tester) async {
    await pump(
      tester,
      dismissals: [
        const DiverDismissal(
          id: 'd',
          mediaId: 'v1',
          box: IdentificationBox(x: 0.14, y: 0.2, width: 0.2, height: 0.5),
          videoPosition: Duration(milliseconds: 2000),
        ),
      ],
    );

    expect(dot('a'), findsNothing);
  });

  testWidgets('no detector shows no dots', (tester) async {
    diverDetectionEnabled = false;
    addTearDown(resetDiverDetectionEnabled);
    await pump(tester);

    expect(dot('a'), findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    {
      testWidgets('renders a crowd at $size', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await pump(
          tester,
          tracks: [
            _track('a'),
            _track('b', x: 0.5),
            for (var k = 0; k < 10; k++) _track('c$k', x: 0.05 * k),
          ],
          chips: [
            chip('A buddy with a very long name indeed', x: 0.12, atMs: 1250),
          ],
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('with no diver model installed no dots show', (tester) async {
    await pump(tester, diverModel: false);

    expect(dot('a'), findsNothing);
  });

  group('diverNamesDrawn', () {
    Future<bool> drawn(
      WidgetTester tester, {
      LabelMode mode = LabelMode.names,
      bool layerBuilt = true,
    }) async {
      late bool result;
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            labelModeNotifierProvider.overrideWith(
              (ref) => LabelModeNotifier.unstored(mode),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              result = diverNamesDrawn(ref, layerBuilt: layerBuilt);
              return const SizedBox();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('names are drawn with labels on and the layer built', (
      tester,
    ) async {
      expect(await drawn(tester), isTrue);
    });

    testWidgets('not with animal labels off', (tester) async {
      expect(await drawn(tester, mode: LabelMode.off), isFalse);
    });

    testWidgets('not where the diver layer is not built', (tester) async {
      expect(await drawn(tester, layerBuilt: false), isFalse);
    });
  });
}
