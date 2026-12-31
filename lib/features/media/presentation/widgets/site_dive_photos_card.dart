import 'package:flutter/material.dart';

import 'package:submersion/features/media/domain/value_objects/dive_media_scope.dart';
import 'package:submersion/features/media/presentation/widgets/dive_photos_card.dart';

/// Site Details card "Media from dives" (issue #5365): the photos and videos
/// from the dives logged at [siteId] (issue #4502), drawn by
/// [DivePhotosCard], which the dive center page shares (issue #1744).
class SiteDivePhotosCard extends StatelessWidget {
  final String siteId;

  /// How many media items the site's dives hold.
  final int count;

  const SiteDivePhotosCard({
    super.key,
    required this.siteId,
    required this.count,
  });

  @override
  Widget build(BuildContext context) =>
      DivePhotosCard(scope: DiveMediaScope.site(siteId), count: count);
}
