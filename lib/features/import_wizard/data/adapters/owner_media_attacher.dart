import 'dart:io';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';

final _log = LoggerService.forClass(OwnerMediaAttachment);

/// One picture or document the import wizard resolved on disk, ready to be
/// linked to a site or a piece of gear: exactly one of [siteId] and
/// [equipmentId] (#5944).
class OwnerMediaAttachment {
  final File file;
  final String? siteId;
  final String? equipmentId;
  final String? caption;

  const OwnerMediaAttachment({
    required this.file,
    this.siteId,
    this.equipmentId,
    this.caption,
  });
}

/// Links the resolved media entries that name a site (`_siteRef`) or a piece
/// of gear (`_equipmentRef`) rather than a dive, the counterpart of
/// `UniversalAdapter.attachResolvedPhotos` for dive photos (#5944).
///
/// An entry whose owner did not come out of this import, or that the review
/// step deselected, is skipped. A link failure is logged and skipped rather
/// than thrown: the import has already succeeded and must not be undone by
/// one picture. Returns how many entries were linked.
Future<int> attachResolvedOwnerMedia({
  required List<Map<String, dynamic>> media,
  required Map<int, String> resolvedPathByIndex,
  required Map<String, String> siteIdByUddfId,
  required Map<String, String> equipmentIdByUddfId,
  Set<int>? selectedIndices,
  required Future<void> Function(OwnerMediaAttachment attachment) attach,
  ImportCancellationToken? cancelToken,
}) async {
  var attached = 0;
  for (final MapEntry(key: index, value: path) in resolvedPathByIndex.entries) {
    if (cancelToken?.isCancelled ?? false) break;
    if (index < 0 || index >= media.length) continue;
    if (selectedIndices != null && !selectedIndices.contains(index)) continue;
    final entry = media[index];
    final siteRef = entry['_siteRef'];
    final equipmentRef = entry['_equipmentRef'];
    final siteId = siteRef is String ? siteIdByUddfId[siteRef] : null;
    final equipmentId = siteId == null && equipmentRef is String
        ? equipmentIdByUddfId[equipmentRef]
        : null;
    if (siteId == null && equipmentId == null) continue;
    final caption = entry['caption'];
    try {
      await attach(
        OwnerMediaAttachment(
          file: File(path),
          siteId: siteId,
          equipmentId: equipmentId,
          caption: caption is String ? caption : null,
        ),
      );
      attached++;
    } catch (e) {
      _log.warning('Failed to attach imported file "$path": $e');
    }
  }
  return attached;
}
