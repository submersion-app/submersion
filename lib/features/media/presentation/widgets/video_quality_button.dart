import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Which version of a server video plays (issue #6158): the button names
/// it, and its menu switches between the server's smaller copy and the
/// original.
class VideoQualityButton extends StatelessWidget {
  const VideoQualityButton({
    super.key,
    required this.playing,
    required this.originalBytes,
    required this.onPick,
  });

  /// The version on screen.
  final VideoVersion playing;

  /// How long the original is, or null when the server did not say.
  final int? originalBytes;

  /// The diver picked the other version.
  final ValueChanged<VideoVersion> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Tooltip(
      message: l10n.media_quality_tooltip,
      child: FilledButton.tonalIcon(
        key: const Key('videoQuality'),
        icon: const Icon(Icons.high_quality_outlined),
        label: Text(switch (playing) {
          VideoVersion.smaller => l10n.media_quality_auto,
          VideoVersion.original => l10n.media_quality_original,
        }),
        onPressed: () => unawaited(_open(context)),
      ),
    );
  }

  /// A menu of its own route, as the labels menu is: the controls hide on
  /// their clock while a video plays, and a menu that went with the button
  /// would close under the diver's finger.
  Future<void> _open(BuildContext context) async {
    final l10n = context.l10n;
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final bytes = originalBytes;
    final picked = await showMenu<VideoVersion>(
      context: context,
      position: RelativeRect.fromRect(
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size,
        Offset.zero & overlay.size,
      ),
      items: [
        CheckedPopupMenuItem(
          key: const ValueKey('video_quality_auto'),
          value: VideoVersion.smaller,
          checked: playing == VideoVersion.smaller,
          child: _Choice(
            name: l10n.media_quality_auto,
            detail: l10n.media_quality_autoHint,
          ),
        ),
        CheckedPopupMenuItem(
          key: const ValueKey('video_quality_original'),
          value: VideoVersion.original,
          checked: playing == VideoVersion.original,
          child: _Choice(
            name: l10n.media_quality_original,
            detail: bytes == null ? null : formatBytes(bytes),
          ),
        ),
      ],
    );
    if (picked != null && picked != playing) onPick(picked);
  }
}

/// A choice's name over a line about it.
class _Choice extends StatelessWidget {
  const _Choice({required this.name, required this.detail});

  final String name;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = this.detail;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(name),
          if (detail != null)
            Text(
              detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
