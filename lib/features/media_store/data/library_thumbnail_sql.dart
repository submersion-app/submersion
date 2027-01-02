import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

/// Whether a row of [m] keeps only a thumbnail in the media store: the SQL
/// twin of [LibraryThumbnailRule.covers]. Never NULL, so it can be negated.
Expression<bool> coveredByLibraryRule(
  $MediaTable m,
  LibraryThumbnailRule rule,
) {
  if (rule.isOff) return const Constant(false);
  final device = rule.deviceId;
  final own = rule.library == null || device == null
      ? const Constant(false)
      : m.originDeviceId.isNotNull() & m.originDeviceId.equals(device);
  final hasAppleId =
      m.cloudAssetId.isNotNull() & m.cloudAssetId.equals('').not();
  return m.sourceType.equals(MediaSourceType.platformGallery.name) &
      ((own & Constant(rule.ownIsOn)) |
          (own.not() & (hasAppleId.not() | Constant(rule.apple))));
}
