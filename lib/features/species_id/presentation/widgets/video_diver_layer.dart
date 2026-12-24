import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/helpers/face_box_geometry.dart';
import 'package:submersion/features/media/presentation/widgets/video_playhead_builder.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/video_diver_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The divers followed through a video (issue #5887), in step with
/// [playback], playing and paused: a person dot on each one nobody has
/// named, and on each one a people tag names a person marker with the
/// name in a pill, as a named animal is labelled; both follow the diver. A dismissed diver shows nothing.
///
/// A dot takes a tap playing or paused, on an [editable] video with its
/// [sitting] open: it [pause]s the video first, then [onTapDot] asks who
/// it is at the paused moment. Names take no taps.
class VideoDiverLayer extends ConsumerWidget {
  const VideoDiverLayer({
    super.key,
    required this.playback,
    required this.item,
    this.sitting,
    required this.editable,
    this.bottomInset = 0,
    required this.onTapDot,
    required this.pause,
  });

  final ValueListenable<VideoPlayerValue> playback;
  final MediaItem item;
  final EditSession<PhotoRecord>? sitting;
  final bool editable;

  /// How far up from the bottom the viewer's controls reach: no dot or
  /// name is drawn there.
  final double bottomInset;

  /// A dot was tapped: the diver's [track], its box at the paused moment
  /// [at].
  final void Function(DiverTrack track, IdentificationBox box, Duration at)
  onTapDot;

  /// Pauses the video, before a dot's tap asks who it is.
  final Future<void> Function() pause;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!marineLifeLabelsShown || !diverDetectionEnabled) {
      return const SizedBox.shrink();
    }
    if (ref.watch(labelModeNotifierProvider) == LabelMode.off) {
      return const SizedBox.shrink();
    }
    final session = sitting;
    if (session == null || session.isDisposed) return _divers(context, ref);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => _divers(context, ref),
    );
  }

  Widget _divers(BuildContext context, WidgetRef ref) {
    final shown = videoDiversShown(ref, item.id, sitting);
    if (shown.tracks.isEmpty) return const SizedBox.shrink();
    final session = sitting;
    final canTap = editable && session != null && !session.isDisposed;
    final l10n = context.l10n;
    return VideoPlayheadBuilder(
      playback: playback,
      builder: (context, value, playhead) {
        if (value.size.isEmpty) return const SizedBox.shrink();
        final labels = shown.labelsAt(playhead.inMilliseconds);
        if (labels.isEmpty) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, box) {
            final picture = containedImageRect(value.size, box.biggest);
            final floor = box.biggest.height - bottomInset;
            Rect rectOf(IdentificationBox b) => Rect.fromLTWH(
              picture.left + b.x * picture.width,
              picture.top + b.y * picture.height,
              b.width * picture.width,
              b.height * picture.height,
            );
            // Each diver's widgets keyed by its track, so a diver coming
            // or going mid-tap leaves the others' taps where they are.
            return Stack(
              children: [
                for (final label in labels)
                  if (label.tag case final tag?)
                    // The pill stays above the controls by itself.
                    Positioned.fill(
                      key: ValueKey('video_diver_named_${label.trackId}'),
                      child: Stack(
                        children: _named(
                          label,
                          rectOf(label.box),
                          picture,
                          floor,
                          tag.isMe
                              ? l10n.media_people_me
                              : (shown.chips[tag.id]?.buddyName ?? ''),
                        ),
                      ),
                    )
                  else if (rectOf(label.box).center.dy < floor)
                    Positioned.fromRect(
                      key: ValueKey('video_diver_spot_${label.trackId}'),
                      rect: touchTarget(rectOf(label.box).center),
                      child: _dot(
                        key: ValueKey('video_diver_dot_${label.trackId}'),
                        label: canTap
                            ? l10n.media_species_unnamedDiver
                            : l10n.media_species_unnamedDiverLocked,
                        onTap: canTap
                            ? () => _tapped(
                                shown.tracks[label.trackId]!,
                                label.box,
                              )
                            : null,
                      ),
                    ),
              ],
            );
          },
        );
      },
    );
  }

  /// A named diver, drawn as a named animal is (issue #5887): a person
  /// marker on the diver, and the person's name in a pill above it, joined
  /// by a thin line. Takes no taps.
  List<Widget> _named(
    DiverLabel label,
    Rect onScreen,
    Rect picture,
    double floor,
    String name,
  ) => namedDiverLabelParts(
    onScreen: onScreen,
    picture: picture,
    floor: floor,
    name: name,
    markerKey: ValueKey('video_diver_marker_${label.trackId}'),
  );

  /// Pauses a playing video, then asks who [track] is at the paused frame.
  /// Where the player's position falls outside the track (it can lag or
  /// lead the frame shown), at the track's sample nearest it, its moment
  /// and box: a tag made there names the track, so the name follows the
  /// diver. [drawn] is the box shown when tapped, for a track with no
  /// samples.
  Future<void> _tapped(DiverTrack track, IdentificationBox drawn) async {
    if (playback.value.isPlaying) await pause();
    final at = playback.value.position;
    final there = pathBoxAt(track.path, at.inMilliseconds);
    if (there != null || track.path.isEmpty) {
      onTapDot(track, there ?? drawn, at);
      return;
    }
    final nearest = track.path.reduce(
      (a, b) =>
          (b.ms - at.inMilliseconds).abs() < (a.ms - at.inMilliseconds).abs()
          ? b
          : a,
    );
    onTapDot(track, nearest.box, Duration(milliseconds: nearest.ms));
  }

  /// A dot that is a button while it takes taps, see-through otherwise.
  Widget _dot({
    required Key key,
    required String label,
    required VoidCallback? onTap,
  }) {
    const dot = Center(child: TrackDot(icon: Icons.person));
    if (onTap == null) {
      return IgnorePointer(
        key: key,
        child: Semantics(label: label, child: dot),
      );
    }
    return Semantics(
      key: key,
      button: true,
      label: label,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: dot,
      ),
    );
  }
}
