import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_layout.dart';
import 'package:submersion/features/media/presentation/export/label_fade_slices.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';

import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';

import '../../../species_id/data/identification_fixtures.dart';

/// The overlay an export draws, as sprites and where they go (issue #5143).
void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('sprites'));
  tearDown(() => dir.delete(recursive: true));

  const frame = Size(1280, 720);
  const units = AppSettings();

  Future<OverlayBuild> build(
    OverlaySources sources, {
    OverlayExportChoices choices = const OverlayExportChoices(),
    int clipMs = 60000,
  }) => buildOverlayTimeline(
    sources,
    choices,
    outputSize: frame,
    clipMs: clipMs,
    spriteDir: dir,
    locale: const Locale('en'),
    theme: ThemeData(),
  );

  // Changes every second second: thirty readouts over a minute.
  PerdixFaceData everyTwo(int s) =>
      PerdixFaceData(diveTimeSeconds: s ~/ 2 * 2, depthMeters: 12.3);

  testWidgets('one face image per readout that differs, every file written', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final result = await build(
        OverlaySources(faceAt: everyTwo, units: units),
        choices: const OverlayExportChoices(profile: false, species: false),
      );
      final timeline = result.timeline;
      expect(timeline.placements, hasLength(30));
      expect(timeline.sprites.length, lessThanOrEqualTo(30));
      for (final sprite in timeline.sprites) {
        expect(File(sprite.path).existsSync(), isTrue);
        expect(p.isWithin(dir.path, sprite.path), isTrue);
      }
      expect(timeline.placements.first.startMs, 0);
      expect(timeline.placements.first.endMs, 2000);
    });
  });

  testWidgets('the face sits where the choices put it', (tester) async {
    await tester.runAsync(() async {
      const fraction = Offset(0.25, 0.75);
      final result = await build(
        OverlaySources(faceAt: everyTwo, units: units),
        choices: const OverlayExportChoices(
          profile: false,
          species: false,
          faceFraction: fraction,
        ),
        clipMs: 1000,
      );
      final layout = OverlayLayout(frame, OverlaySize.medium);
      final rect = result.timeline.placements.single.rectAt(0);
      final want = layout.place(
        fraction,
        Size(rect.width / layout.scale, rect.height / layout.scale),
      );
      expect(rect.left, closeTo(want.left, 0.01));
      expect(rect.top, closeTo(want.top, 0.01));
      expect(rect.width, closeTo(PerdixFace.defaultWidth * layout.scale, 0.01));
    });
  });

  testWidgets('a layer turned off is not drawn', (tester) async {
    await tester.runAsync(() async {
      final result = await build(
        OverlaySources(
          faceAt: everyTwo,
          profile: [
            for (var i = 0; i < 10; i++)
              DiveProfilePoint(timestamp: i * 10, depth: i.toDouble()),
          ],
          units: units,
        ),
        choices: const OverlayExportChoices(face: false, profile: false),
        clipMs: 3000,
      );
      expect(result.timeline.isEmpty, isTrue);
    });
  });

  testWidgets('a profile image a second, below the face', (tester) async {
    await tester.runAsync(() async {
      final result = await build(
        OverlaySources(
          faceAt: everyTwo,
          profile: [
            for (var i = 0; i < 10; i++)
              DiveProfilePoint(timestamp: i * 10, depth: i.toDouble()),
          ],
          units: units,
        ),
        choices: const OverlayExportChoices(species: false),
        clipMs: 4000,
      );
      // Four profile seconds, then two face readouts on top.
      expect(result.timeline.placements, hasLength(6));
      final faceRect = result.timeline.placements.last.rectAt(0);
      expect(
        faceRect.width,
        greaterThan(result.timeline.placements.first.rectAt(0).width),
      );
    });
  });

  testWidgets('a named fish is a line, a dot and a pill; one pill image a '
      'name', (tester) async {
    await tester.runAsync(() async {
      final result = await build(
        OverlaySources(
          species: [
            track('a', confident: true),
            track('b', confident: true, startMs: 3000, endMs: 4000),
          ],
          units: units,
        ),
        clipMs: 5000,
      );
      final placements = result.timeline.placements;
      // Each fish fades in and out (issue #5375): more than one full-strength
      // line, dot and pill each.
      expect(placements.length, greaterThan(6));
      expect(placements.length % 3, 0);
      // Both fish are the fixture's species: line, dot and pill share images,
      // in full and at each fade step.
      expect(
        placements.map((p) => p.spriteId).toSet(),
        hasLength(3 * exportFadeLevels),
      );
      expect(result.timeline.sprites, hasLength(3 * exportFadeLevels));
    });
  });

  testWidgets('a fish\'s fade is one picture at a time, inside its run '
      '(issue #5375)', (tester) async {
    await tester.runAsync(() async {
      final result = await build(
        OverlaySources(species: [track('a', confident: true)], units: units),
        clipMs: 5000,
      );
      final placements = result.timeline.placements;
      // Line, dot and pill in turn, slice after slice.
      final lines = [
        for (var k = 0; k < placements.length; k += 3) placements[k],
      ];
      for (var k = 1; k < lines.length; k++) {
        expect(lines[k].startMs, greaterThanOrEqualTo(lines[k - 1].endMs));
      }
      // Seen from 1000 ms to 2000 ms; exported from its first 100 ms key.
      expect(lines.first.startMs, greaterThanOrEqualTo(1000));
      expect(lines.last.endMs, lessThanOrEqualTo(2000));
      for (var k = 0; k < placements.length; k += 3) {
        expect(placements[k + 1].startMs, placements[k].startMs);
        expect(placements[k + 2].endMs, placements[k].endMs);
      }
    });
  });

  testWidgets('a video\'s names are worked out off the UI isolate whatever '
      'the caller\'s progress callback holds', (tester) async {
    await tester.runAsync(() async {
      // The app's callback reaches the progress dialog's notifier, and from
      // there objects no isolate message can carry; a port stands for them.
      final port = ReceivePort();
      addTearDown(port.close);
      final result = await buildOverlayTimeline(
        OverlaySources(species: [track('a', confident: true)], units: units),
        const OverlayExportChoices(face: false, profile: false),
        outputSize: frame,
        clipMs: 5000,
        spriteDir: dir,
        locale: const Locale('en'),
        theme: ThemeData(),
        onProgress: (_) => port.hashCode,
      );
      // Line, dot and pill, in full and through each fade step (#5375).
      expect(result.timeline.placements.length, greaterThan(3));
      expect(result.timeline.placements.length % 3, 0);
    });
  });

  testWidgets('progress reaches the end', (tester) async {
    await tester.runAsync(() async {
      final seen = <double>[];
      await buildOverlayTimeline(
        OverlaySources(faceAt: everyTwo, units: units),
        const OverlayExportChoices(profile: false, species: false),
        outputSize: frame,
        clipMs: 4000,
        spriteDir: dir,
        locale: const Locale('en'),
        theme: ThemeData(),
        onProgress: seen.add,
      );
      expect(seen.last, 1.0);
    });
  });

  testWidgets('Cancel stops the drawing between images', (tester) async {
    await tester.runAsync(() async {
      final cancel = ColorEncodeCancel();
      await expectLater(
        buildOverlayTimeline(
          OverlaySources(faceAt: everyTwo, units: units),
          const OverlayExportChoices(profile: false, species: false),
          outputSize: frame,
          clipMs: 60000,
          spriteDir: dir,
          locale: const Locale('en'),
          theme: ThemeData(),
          cancel: cancel,
          onProgress: (_) => cancel.cancel(),
        ),
        throwsA(isA<TranscodeCancelledException>()),
      );
      // Stopped after the first image, not after all thirty.
      expect(dir.listSync(), hasLength(1));
    });
  });

  testWidgets('the seconds before the dive share one profile image', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final result = await buildOverlayTimeline(
        OverlaySources(
          profile: [
            for (var i = 0; i <= 9; i++)
              DiveProfilePoint(timestamp: i * 10, depth: i.toDouble()),
          ],
          baseElapsedSeconds: -5,
          units: units,
        ),
        const OverlayExportChoices(face: false, species: false),
        outputSize: frame,
        clipMs: 10000,
        spriteDir: dir,
        locale: const Locale('en'),
        theme: ThemeData(),
      );
      // Seconds -5 to 0 read as the dive's start: one image, then 1 to 4.
      expect(result.timeline.placements, hasLength(5));
      expect(result.timeline.placements.first.endMs, 6000);
    });
  });

  testWidgets('the dot and the line keep room for their shadows', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final result = await build(
        OverlaySources(species: [track('a', confident: true)], units: units),
        clipMs: 3000,
      );
      // Placements per animal: line, dot, pill. At 1280x720, medium, a
      // logical pixel is an output pixel.
      final line = result.timeline.placements[0].rectAt(1000);
      final dot = result.timeline.placements[1].rectAt(1000);
      expect(dot.width, closeTo(TrackDot.size + 2 * shadowRoom, 0.01));
      expect(line.width, closeTo(1.5 + 2 * shadowRoom, 0.01));
    });
  });

  group('named divers (issue #5887)', () {
    const diverBox = IdentificationBox(x: 0.5, y: 0.3, width: 0.2, height: 0.5);
    final diver = ExportedDiverTrack(
      trackId: 't',
      path: [
        for (var ms = 1000; ms <= 3000; ms += 250)
          TrackSample(ms: ms, box: diverBox),
      ],
      names: const [DiverNameMoment(ms: 2000, name: 'Sam')],
    );
    const onlyDivers = OverlayExportChoices(
      face: false,
      profile: false,
      species: false,
      divers: true,
    );

    String rects(OverlayPlacement p) => [
      p.startMs,
      p.endMs,
      for (final k in p.keys)
        '${k.timeMs}:${k.rect.left},${k.rect.top},${k.rect.width}',
    ].join('|');

    test('without diver paths: the count and every other field kept', () {
      final full = OverlaySources(
        diverTracks: [
          diver,
          diver.copyWith(trackId: 'u'),
        ],
        species: [track('a', confident: true)],
        speciesNames: const {'sp': 'Name'},
        diverReason: null,
        speciesReason: LayerUnavailable.noNames,
        baseElapsedSeconds: 42,
        scannedMs: 1000,
        videoMs: 2000,
        units: units,
      );
      final light = full.withoutDiverPaths();
      expect(light.namedDiverCount, 2);
      expect(light.diverTracks.every((t) => t.path.isEmpty), isTrue);
      expect(light.diverTracks.map((t) => t.names), [diver.names, diver.names]);
      expect(light.species, full.species);
      expect(light.speciesNames, full.speciesNames);
      expect(light.speciesReason, LayerUnavailable.noNames);
      expect(light.diverReason, isNull);
      expect(light.baseElapsedSeconds, 42);
      expect(light.scannedMs, 1000);
      expect(light.videoMs, 2000);
    });

    testWidgets('a named diver is a line, a person marker and a pill, never '
        'faded', (tester) async {
      await tester.runAsync(() async {
        final result = await build(
          OverlaySources(diverTracks: [diver], units: units),
          choices: onlyDivers,
          clipMs: 4000,
        );
        final placements = result.timeline.placements;
        expect(placements, hasLength(3));
        for (final p in placements) {
          expect(p.startMs, 1000);
          expect(p.endMs, 3100);
        }
        final pill = placements[2].keys.first.rect;
        expect(pill.left, greaterThanOrEqualTo(0));
        expect(pill.top, greaterThanOrEqualTo(0));
        expect(pill.left + pill.width, lessThanOrEqualTo(frame.width));

        // The marker is the person icon, larger than a fish's plain dot.
        final fish = await build(
          OverlaySources(species: [track('a', confident: true)], units: units),
          choices: const OverlayExportChoices(face: false, profile: false),
          clipMs: 4000,
        );
        int widthOf(OverlayBuild b, OverlayPlacement p) =>
            b.timeline.sprites.firstWhere((s) => s.id == p.spriteId).width;
        expect(
          widthOf(result, placements[1]),
          greaterThan(widthOf(fish, fish.timeline.placements[1])),
        );
      });
    });

    testWidgets('with diver names off, none are drawn', (tester) async {
      await tester.runAsync(() async {
        final result = await build(
          OverlaySources(diverTracks: [diver], units: units),
          choices: onlyDivers.copyWith(divers: false),
          clipMs: 4000,
        );
        expect(result.timeline.placements, isEmpty);
      });
    });

    testWidgets('species are drawn the same with a named diver beside them, '
        'divers after them and under the face', (tester) async {
      await tester.runAsync(() async {
        final fishOnly = await build(
          OverlaySources(
            species: [track('a', confident: true)],
            faceAt: everyTwo,
            units: units,
          ),
          choices: const OverlayExportChoices(profile: false),
          clipMs: 4000,
        );
        final both = await build(
          OverlaySources(
            species: [track('a', confident: true)],
            diverTracks: [diver],
            faceAt: everyTwo,
            units: units,
          ),
          choices: const OverlayExportChoices(profile: false, divers: true),
          clipMs: 4000,
        );
        const faces = 2;
        final fishCount = fishOnly.timeline.placements.length - faces;
        final withDivers = both.timeline.placements;
        expect(withDivers.length, fishOnly.timeline.placements.length + 3);
        expect(
          [for (final p in withDivers.take(fishCount)) rects(p)],
          [
            for (final p in fishOnly.timeline.placements.take(fishCount))
              rects(p),
          ],
        );
        // Then the diver's three, then the face's readouts on top.
        for (final p in withDivers.skip(fishCount).take(3)) {
          expect(p.startMs, 1000);
        }
        expect(
          [for (final p in withDivers.skip(fishCount + 3)) rects(p)],
          [
            for (final p in fishOnly.timeline.placements.skip(fishCount))
              rects(p),
          ],
        );
      });
    });

    testWidgets('a photo\'s named diver is three still pieces', (tester) async {
      await tester.runAsync(() async {
        final result = await build(
          const OverlaySources(
            diverMarks: [ExportedDiverMark(box: diverBox, name: 'Me')],
            units: units,
          ),
          choices: onlyDivers,
          clipMs: 0,
        );
        final placements = result.timeline.placements;
        expect(placements, hasLength(3));
        for (final p in placements) {
          expect(p.keys, hasLength(1));
        }
      });
    });
  });
}
