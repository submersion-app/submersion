import 'package:flutter/material.dart';

import 'package:submersion/features/media/presentation/widgets/media_viewer_notice.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Still loading. Tap to retry." on a viewer page whose full image is slow
/// and whose thumbnail stays up meanwhile (issue #3338).
class MediaViewerStillLoading extends StatelessWidget {
  const MediaViewerStillLoading({
    super.key,
    required this.picture,
    required this.onRetry,
  });

  /// The thumbnail's size, whose shape says how much of the page it covers.
  final Size picture;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MediaViewerNotice(
    picture: picture,
    icon: Icons.hourglass_empty,
    text: context.l10n.media_unavailablePlaceholder_stillFetching,
    onTap: onRetry,
  );
}
