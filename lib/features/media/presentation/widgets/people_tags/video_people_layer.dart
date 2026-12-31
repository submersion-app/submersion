import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/people_tags/face_box_layer.dart';
import 'package:submersion/features/media/presentation/widgets/people_tags/people_tag_editor.dart';
import 'package:submersion/features/media/presentation/widgets/people_tags/people_tag_viewer_mixin.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/video_diver_providers.dart';

/// People tags over a playing or paused video (issue #1745). Outside tag
/// mode it draws the boxes at the paused frame, none while playing; in tag
/// mode the editor takes the taps the player would.
class VideoPeopleLayer extends StatelessWidget {
  final VideoPlayerController controller;
  final MediaItem item;
  final PeopleTagSession people;
  final bool showOverlay;

  /// Whether the diver layer is built over this video (the page on screen,
  /// labels not hidden): a tag naming a diver gives way to its pill only
  /// then (issue #5887).
  final bool diverLayerBuilt;

  const VideoPeopleLayer({
    super.key,
    required this.controller,
    required this.item,
    required this.people,
    required this.showOverlay,
    this.diverLayerBuilt = false,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        if (!people.active) {
          // A tag naming a diver the app follows shows as that diver's
          // moving name instead (issue #5887).
          return Consumer(
            builder: (context, ref, _) => FaceBoxLayer(
              sitting: people.sitting,
              mediaId: item.id,
              imageSize: value.size,
              visible: showOverlay && !value.isPlaying,
              showAt: value.position,
              hiddenTagIds: diverNamesDrawn(ref, layerBuilt: diverLayerBuilt)
                  ? videoDiversShown(
                      ref,
                      item.id,
                      people.sitting,
                    ).pillTagIdsAt(value.position.inMilliseconds)
                  : const {},
            ),
          );
        }
        if (value.size.isEmpty) return const SizedBox.shrink();
        return PeopleTagEditor(
          sitting: people.sitting,
          mediaId: item.id,
          imageSize: value.size,
          showAt: value.position,
          selectedTagId: people.selectedTagId,
          pendingBox: people.pendingBoxFor(item.id),
          canPlace: people.canPlace(
            item,
            videoSize: value.size,
            videoReady: value.isInitialized && !value.hasError,
          ),
          onPlace: (box) => people.onPlace(item, box, value.position),
          onSelect: people.onSelect,
          onMove: people.onMove,
        );
      },
    );
  }
}
