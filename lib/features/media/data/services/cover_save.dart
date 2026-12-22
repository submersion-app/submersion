import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';

/// Writes a sitting's cover on Save (issue #2023), after the sitting's other
/// held writes, so a held unlink has landed first. A held cover that no
/// longer qualifies by then (its photo unlinked in the same sitting) is
/// written as no cover rather than failing the Save.
Future<void> writeSittingCover(
  CoverPhotoRepository covers, {
  required CoverOwner owner,
  required String ownerId,
  required String? before,
  required String? after,
}) async {
  if (after == before) return;
  final usable =
      after != null && await covers.coverFor(owner, ownerId, after) != null;
  final target = usable ? after : null;
  if (target == before) return;
  await covers.setCover(owner, ownerId, target);
}
