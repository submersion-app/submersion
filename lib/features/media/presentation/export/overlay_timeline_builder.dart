import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/media/domain/overlay_export/face_second_runs.dart';
import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_layout.dart';
import 'package:submersion/features/media/presentation/export/overlay_sprite_renderer.dart';
import 'package:submersion/features/media/presentation/export/diver_label_runs.dart';
import 'package:submersion/features/media/presentation/export/label_fade_slices.dart';
import 'package:submersion/features/media/presentation/export/species_label_runs.dart';
import 'package:submersion/features/media/presentation/widgets/mini_dive_profile_overlay.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';

/// What one item's export can draw (issue #5143), gathered from its dive
/// and its identifications. A layer with nothing behind it is null or
/// empty, and is not drawn whatever the choices say.
class OverlaySources {
  const OverlaySources({
    this.faceAt,
    this.profile,
    this.baseElapsedSeconds = 0,
    this.species = const [],
    this.unconfirmedSpeciesIds = const {},
    this.speciesNames = const {},
    this.packNames = PackNames.empty,
    required this.units,
    this.diveReason,
    this.speciesReason,
    this.diverTracks = const [],
    this.diverMarks = const [],
    this.diverReason,
    this.scannedMs,
    this.videoMs,
  });

  /// The readout at a dive second: the viewer's resolver.
  final PerdixFaceData Function(int elapsedSecond)? faceAt;

  /// The dive profile, sorted by time, for the mini chart.
  final List<DiveProfilePoint>? profile;

  /// Seconds into the dive at the item's capture (a video's first frame).
  final int baseElapsedSeconds;

  /// The item's identifications: tracks for a video, detections for a
  /// photo.
  final List<MediaIdentification> species;
  final Set<String> unconfirmedSpeciesIds;

  /// The diver's tagged species' names, by id, as the viewer shows them.
  final Map<String, String> speciesNames;

  /// The pack's names for suggestions, in the app's language (issue #5448).
  final PackNames packNames;

  final UnitFormatterSettings units;

  /// Why the face and the profile cannot be drawn, or null.
  final LayerUnavailable? diveReason;

  /// Why species names cannot be drawn, or null.
  final LayerUnavailable? speciesReason;

  /// A video's named divers (issue #5887).
  final List<ExportedDiverTrack> diverTracks;

  /// A photo's named divers.
  final List<ExportedDiverMark> diverMarks;

  /// Why diver names cannot be drawn, or null.
  final LayerUnavailable? diverReason;

  /// How many named divers the item carries.
  int get namedDiverCount => diverTracks.length + diverMarks.length;

  /// These sources with each named track's path dropped: what the export
  /// sheet keeps for an item it does not preview, which needs only the
  /// count. The export reads an item's sources again for itself.
  OverlaySources withoutDiverPaths() => OverlaySources(
    faceAt: faceAt,
    profile: profile,
    baseElapsedSeconds: baseElapsedSeconds,
    species: species,
    unconfirmedSpeciesIds: unconfirmedSpeciesIds,
    speciesNames: speciesNames,
    packNames: packNames,
    units: units,
    diveReason: diveReason,
    speciesReason: speciesReason,
    diverTracks: [for (final t in diverTracks) t.copyWith(path: const [])],
    diverMarks: diverMarks,
    diverReason: diverReason,
    scannedMs: scannedMs,
    videoMs: videoMs,
  );

  /// How much of a video its scan has covered, when it has not covered it
  /// all: labels are drawn only there.
  final int? scannedMs;
  final int? videoMs;
}

/// Room left around the dot's and the joining line's images for the shadows
/// the viewer draws under them, in logical pixels.
const double shadowRoom = 4;

/// An export's overlay, its sprites written as PNGs in a folder of its own.
class OverlayBuild {
  const OverlayBuild(this.timeline);

  final OverlayTimeline timeline;
}

/// Draws every overlay piece [choices] asks for and [sources] has, for a
/// clip [clipMs] long (0 for a photo) on an [outputSize] frame, and works
/// out where each sits over time (issue #5143).
///
/// The pieces are the viewer's own widgets, drawn off screen at the frame's
/// scale and written as PNGs into [spriteDir], one image per readout or
/// chart second that differs from the one before, and one per name: a
/// long clip's images are never all held in memory. Species go underneath,
/// then named divers (issue #5887), then the profile, then the face on top.
Future<OverlayBuild> buildOverlayTimeline(
  OverlaySources sources,
  OverlayExportChoices choices, {
  required Size outputSize,
  required int clipMs,
  required Directory spriteDir,
  required Locale locale,
  required ThemeData theme,
  void Function(double fraction)? onProgress,
  ColorEncodeCancel? cancel,
}) async {
  final layout = OverlayLayout(outputSize, choices.size);
  final scale = layout.scale;
  final l10n = lookupAppLocalizations(locale);
  final sprites = <OverlaySprite>[];
  final placements = <OverlayPlacement>[];
  var nextId = 1;

  Future<(OverlaySprite, Size)> draw(Widget widget, Size room) async {
    // Checked before each image: a long clip draws hundreds.
    if (cancel?.isCancelled ?? false) throw const TranscodeCancelledException();
    final rendered = await renderOverlayWidget(
      widget,
      maxLogicalSize: room,
      pixelRatio: scale,
      locale: locale,
      theme: theme,
    );
    try {
      final png = await rendered.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      final id = nextId++;
      final file = File(p.join(spriteDir.path, '$id.png'));
      await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      final sprite = OverlaySprite(
        id: id,
        path: file.path,
        width: rendered.image.width,
        height: rendered.image.height,
      );
      sprites.add(sprite);
      return (sprite, rendered.logicalSize);
    } finally {
      rendered.image.dispose();
    }
  }

  OverlayRect rectOf(Rect r) => OverlayRect(r.left, r.top, r.width, r.height);

  // Worked out first, so progress knows the whole.
  final faceAt = choices.face ? sources.faceAt : null;
  final faceRuns = faceAt == null
      ? const <FaceRun>[]
      : faceSecondRuns(
          clipMs: clipMs,
          baseElapsedSeconds: sources.baseElapsedSeconds,
          keyAt: faceAt,
        );
  final profile = choices.profile ? sources.profile : null;
  final profileRuns = profile == null || profile.isEmpty
      ? const <FaceRun>[]
      : faceSecondRuns(
          clipMs: clipMs,
          baseElapsedSeconds: sources.baseElapsedSeconds,
          // Outside the dive the chart reads its first or last moment, so
          // those seconds share one image.
          keyAt: (s) =>
              s.clamp(profile.first.timestamp, profile.last.timestamp),
        );
  final shown = sources.species;
  final unconfirmed = sources.unconfirmedSpeciesIds;
  final labelRuns = !choices.species || shown.isEmpty
      ? const <LabelRun>[]
      : clipMs > 0
      // Every track every 100 ms of a long clip: off the UI isolate, so
      // the app (and the dialog's Cancel) stays responsive.
      ? await _speciesLabelRunsOffThread(
          shown: shown,
          unconfirmedSpeciesIds: unconfirmed,
          clipMs: clipMs,
          frame: outputSize,
          scale: scale,
        )
      : photoLabelRuns(
          shown: sources.species,
          unconfirmedSpeciesIds: sources.unconfirmedSpeciesIds,
          frame: outputSize,
          scale: scale,
        );
  final diverRuns = !choices.divers
      ? const <DiverLabelRun>[]
      : clipMs > 0
      ? sources.diverTracks.isEmpty
            ? const <DiverLabelRun>[]
            : await _diverLabelRunsOffThread(
                tracks: sources.diverTracks,
                clipMs: clipMs,
                frame: outputSize,
                scale: scale,
              )
      : photoDiverRuns(
          marks: sources.diverMarks,
          frame: outputSize,
          scale: scale,
        );
  final total =
      faceRuns.length +
      profileRuns.length +
      labelRuns.length +
      diverRuns.length;
  var done = 0;
  void step() {
    done++;
    onProgress?.call(total == 0 ? 1.0 : done / total);
  }

  final room = Size(outputSize.width / scale, outputSize.height / scale);

  // Species: a line, a dot and a pill for each named animal.
  if (labelRuns.isNotEmpty) {
    // Each picture is drawn once a strength it is shown at: in full, and
    // at each step a name fades through (issue #5375).
    final drawn = <String, (OverlaySprite, Size)>{};
    Future<(OverlaySprite, Size)> drawAt(
      String key,
      int level,
      Widget widget,
      Size room,
    ) async => drawn['$key@$level'] ??= await draw(
      level >= exportFadeLevels
          ? widget
          : Opacity(opacity: level / exportFadeLevels, child: widget),
      room,
    );
    // Drawn with room for the shadows the viewer draws under them, which
    // would otherwise be cut off at the widget's edge.
    Future<(OverlaySprite, Size)> line(int level) => drawAt(
      'line',
      level,
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: shadowRoom),
        child: TrackLine(),
      ),
      const Size(1.5 + 2 * shadowRoom, 40),
    );
    Future<(OverlaySprite, Size)> dot(int level) => drawAt(
      'dot',
      level,
      const Padding(padding: EdgeInsets.all(shadowRoom), child: TrackDot()),
      room,
    );
    for (final run in labelRuns) {
      final label = run.label;
      final name = exportPillName(
        l10n,
        label,
        sources.speciesNames,
        sources.packNames,
      );
      final key = 'pill:${label.kind.name}:$name';
      Future<(OverlaySprite, Size)> pill(int level) =>
          drawAt(key, level, TrackPill(name: name, kind: label.kind), room);
      final (lineKeys, dotKeys, pillKeys) = _labelKeyframes(
        run.keys,
        pillSize: (await pill(exportFadeLevels)).$2 * scale,
        markerSize: (TrackDot.size + 2 * shadowRoom) * scale,
        frame: outputSize,
        scale: scale,
      );
      // In full through the run, and a step at a time where it fades in
      // or out at its stretch's ends.
      for (final slice in labelFadeSlices(
        startMs: run.startMs,
        endMs: run.endMs,
        stretchStartMs: run.stretchStartMs,
        stretchEndMs: run.stretchEndMs,
      )) {
        for (final (sprite, keys) in [
          ((await line(slice.level)).$1, lineKeys),
          ((await dot(slice.level)).$1, dotKeys),
          ((await pill(slice.level)).$1, pillKeys),
        ]) {
          placements.add(
            OverlayPlacement(
              spriteId: sprite.id,
              startMs: slice.startMs,
              endMs: slice.endMs,
              keys: keys,
            ),
          );
        }
      }
      step();
    }
  }

  // Named divers (issue #5887): a line, a person marker and a pill each,
  // as the player draws them, above the animals' names. Never faded.
  if (diverRuns.isNotEmpty) {
    final drawn = <String, (OverlaySprite, Size)>{};
    Future<(OverlaySprite, Size)> drawOnce(
      String key,
      Widget widget,
      Size room,
    ) async => drawn[key] ??= await draw(widget, room);
    for (final run in diverRuns) {
      final line = await drawOnce(
        'line',
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: shadowRoom),
          child: TrackLine(),
        ),
        const Size(1.5 + 2 * shadowRoom, 40),
      );
      final marker = await drawOnce(
        'marker',
        const Padding(
          padding: EdgeInsets.all(shadowRoom),
          child: TrackDot(icon: Icons.person),
        ),
        room,
      );
      final pill = await drawOnce(
        'pill:${run.name}',
        TrackPill(name: run.name, kind: TrackLabelKind.accepted),
        room,
      );
      final (lineKeys, markerKeys, pillKeys) = _labelKeyframes(
        run.keys,
        pillSize: pill.$2 * scale,
        markerSize: (TrackDot.iconSize + 2 * shadowRoom) * scale,
        frame: outputSize,
        scale: scale,
      );
      for (final (sprite, keys) in [
        (line.$1, lineKeys),
        (marker.$1, markerKeys),
        (pill.$1, pillKeys),
      ]) {
        placements.add(
          OverlayPlacement(
            spriteId: sprite.id,
            startMs: run.startMs,
            endMs: run.endMs,
            keys: keys,
          ),
        );
      }
      step();
    }
  }

  // The mini profile, its marker at each second.
  for (final run in profileRuns) {
    final (sprite, size) = await draw(
      MiniDiveProfileOverlay(
        profile: profile!,
        photoElapsedSeconds: run.elapsedSecond,
        photoDepthMeters: MiniDiveProfileOverlay.depthAt(
          profile,
          run.elapsedSecond,
        ),
        settings: sources.units,
      ),
      room,
    );
    placements.add(
      OverlayPlacement(
        spriteId: sprite.id,
        startMs: run.startMs,
        endMs: run.endMs,
        keys: [
          OverlayKeyframe(
            0,
            rectOf(layout.place(choices.profileFraction, size)),
          ),
        ],
      ),
    );
    step();
  }

  // The dive computer face, on top.
  for (final run in faceRuns) {
    final (sprite, size) = await draw(
      PerdixFace(data: faceAt!(run.elapsedSecond), settings: sources.units),
      room,
    );
    placements.add(
      OverlayPlacement(
        spriteId: sprite.id,
        startMs: run.startMs,
        endMs: run.endMs,
        keys: [
          OverlayKeyframe(0, rectOf(layout.place(choices.faceFraction, size))),
        ],
      ),
    );
    step();
  }
  if (total == 0) onProgress?.call(1.0);
  return OverlayBuild(
    OverlayTimeline(sprites: sprites, placements: placements),
  );
}

/// [speciesLabelRuns] on another isolate.
///
/// A closure sent to an isolate carries every variable its scope shares
/// with other closures, not only those it names. Built here, it holds just
/// these parameters; built inside [buildOverlayTimeline] it would carry the
/// caller's progress callback, which reaches widgets no isolate message can
/// take.
Future<List<LabelRun>> _speciesLabelRunsOffThread({
  required List<MediaIdentification> shown,
  required Set<String> unconfirmedSpeciesIds,
  required int clipMs,
  required Size frame,
  required double scale,
}) => Isolate.run(
  () => speciesLabelRuns(
    shown: shown,
    unconfirmedSpeciesIds: unconfirmedSpeciesIds,
    clipMs: clipMs,
    frame: frame,
    scale: scale,
  ),
);

/// [diverLabelRuns] on another isolate, built here for the reason
/// [_speciesLabelRunsOffThread] is.
Future<List<DiverLabelRun>> _diverLabelRunsOffThread({
  required List<ExportedDiverTrack> tracks,
  required int clipMs,
  required Size frame,
  required double scale,
}) => Isolate.run(
  () => diverLabelRuns(
    tracks: tracks,
    clipMs: clipMs,
    frame: frame,
    scale: scale,
  ),
);

/// Where a label's line, marker and pill are at each of [keys], in output
/// pixels on [frame]: the pill ([pillSize]) kept inside the frame, the
/// line from the marker ([markerSize] square, shadow room included) to the
/// pill's near edge. Species names and diver names share it.
(List<OverlayKeyframe>, List<OverlayKeyframe>, List<OverlayKeyframe>)
_labelKeyframes(
  List<LabelKey> keys, {
  required Size pillSize,
  required double markerSize,
  required Size frame,
  required double scale,
}) {
  OverlayRect rectOf(Rect r) => OverlayRect(r.left, r.top, r.width, r.height);
  final lineKeys = <OverlayKeyframe>[];
  final markerKeys = <OverlayKeyframe>[];
  final pillKeys = <OverlayKeyframe>[];
  for (final k in keys) {
    // The pill where it is finally drawn, then the line to its edge.
    final pillRect = _keptInside(
      Rect.fromCenter(
        center: k.pillCentre,
        width: pillSize.width,
        height: pillSize.height,
      ),
      frame,
    );
    final pillEdge = k.pillBelow ? pillRect.top : pillRect.bottom;
    lineKeys.add(
      OverlayKeyframe(
        k.ms,
        OverlayRect(
          k.dot.dx - (0.75 + shadowRoom) * scale,
          k.dot.dy < pillEdge ? k.dot.dy : pillEdge,
          (1.5 + 2 * shadowRoom) * scale,
          (k.dot.dy - pillEdge).abs(),
        ),
      ),
    );
    markerKeys.add(
      OverlayKeyframe(
        k.ms,
        rectOf(
          Rect.fromCenter(center: k.dot, width: markerSize, height: markerSize),
        ),
      ),
    );
    pillKeys.add(OverlayKeyframe(k.ms, rectOf(pillRect)));
  }
  return (lineKeys, markerKeys, pillKeys);
}

/// The name on [label]'s pill: the tagged species' name as the viewer
/// shows it, else the app's name for the animal. The preview and the export
/// both use this, so the preview shows what is written.
String exportPillName(
  AppLocalizations l10n,
  TrackLabel label,
  Map<String, String> speciesNames,
  PackNames packNames,
) {
  final tagged = label.kind == TrackLabelKind.accepted
      ? speciesNames[label.speciesId]
      : null;
  if (tagged != null) return tagged;
  final candidate = label.candidate;
  return candidate == null
      ? ''
      : candidateDisplayName(l10n, candidate.candidate, packNames);
}

/// [r] moved in, as the viewer's pill layout does, to stay inside [frame].
Rect _keptInside(Rect r, Size frame) {
  final dx = r.left < 0
      ? -r.left
      : (r.right > frame.width ? frame.width - r.right : 0.0);
  final dy = r.top < 0
      ? -r.top
      : (r.bottom > frame.height ? frame.height - r.bottom : 0.0);
  return r.shift(Offset(dx, dy));
}
