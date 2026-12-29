import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/services/sync/legacy_wire_keys.dart';

/// The id the merge keys a record by: `id` for most entities, the natural
/// key for the handful that have none. Must agree with the id
/// `SyncDataSerializer.recordIdsFor` emits and
/// `SyncDataSerializer.deleteRecord` accepts, or the entity's rows silently
/// fail to merge -- which is what a missing `divePlanEquipment` case did
/// (issue #1728).
/// A structural test pins every composite-key table to a case here.
String? syncRecordId(String entityType, Map<String, dynamic> record) {
  switch (entityType) {
    case 'settings':
      return record['key'] as String?;
    case 'diveSafetyReviews':
      // PK is dive_id (one marker row per dive), not id.
      return record['diveId'] as String?;
    case 'mediaIdentificationRuns':
      // One run per media, keyed by it (issue #4876).
      return record['mediaId'] as String?;
    case 'diveEquipment':
      return record['id'] as String? ??
          _compositeId(record['diveId'], record['equipmentId']);
    case 'equipmentSetItems':
      return record['id'] as String? ??
          _compositeId(record['setId'], record['equipmentId']);
    case 'divePlanEquipment':
      // Composite (planId, equipmentId), same shape as diveEquipment. The
      // serializer has always keyed it that way in fetchRecord,
      // deleteRecord and allRecordIds; without this case the merge fell
      // through to record['id'], which these rows do not have, so every
      // incoming dive-plan gear row was counted as malformed and never
      // applied.
      return record['id'] as String? ??
          _compositeId(record['planId'], record['equipmentId']);
    default:
      return record['id'] as String?;
  }
}

String? _compositeId(Object? left, Object? right) {
  if (left == null || right == null) return null;
  return '$left|$right';
}

/// Overlays an incoming [remote] row onto the receiver's current [local] row
/// so a column the remote payload OMITS keeps its local value, while every
/// key the remote actually sends -- including an explicit `null` that clears
/// a field (#474) -- wins. A peer on an older build omits every column its
/// schema lacks; without this the receiver would write NULL, or the column's
/// default, over the value it held (#2553). Same-version peers export full
/// rows, so the overlay is a no-op for them. With no [local] row the remote
/// row is new here and applies as sent.
///
/// One exception: a service clock's `anchorSetAt` (v213) says when the
/// diver set its baseline, and a null keeps the pre-v213 rule for it. A
/// pre-v213 peer that CHANGES the baseline sends no set time, and
/// refilling ours would stamp the peer's baseline with a time that belongs
/// to a different date. So a schedule payload that omits the set time but
/// moves the baseline lands with none; one that leaves the baseline alone
/// keeps ours.
///
/// Likewise a site's `countryCode` (v360) names the country its `country`
/// text does. A pre-v360 peer that CHANGES the country sends no code, and
/// keeping ours would put the old country's flag beside the new name, so
/// the code is read afresh from the peer's text; one that leaves the
/// country alone keeps ours.
///
/// Likewise a plan's `summaryPrintedRuntimeMinutes` (v411) is the runtime
/// its own table prints for its `summaryRuntimeSeconds`. A pre-v411 peer
/// that CHANGES the runtime sends no printed figure, and keeping ours would
/// show the old plan's runtime in the saved plans lists, so the plan lands
/// with none and the lists round its total until it is next saved; one
/// that leaves the runtime alone keeps ours.
///
/// The import applies a further rule after this overlay: for the few
/// columns where null means "never held a value" (the diver's pSCR ratio and
/// viewport choice, v262, and Time only zoom choice, v389), an explicit null
/// is dropped as if omitted, so a peer with none keeps ours
/// (`_withoutUnsetNulls` in SyncDataSerializer).
Map<String, dynamic> overlayOntoLocal(
  String entityType,
  Map<String, dynamic> remote,
  Map<String, dynamic>? local,
) {
  if (local == null) return remote;
  // An older peer's legacy spelling is moved to the current name first, or
  // the merged map would carry both and the apply-path rename would keep the
  // local value under the current name, dropping the peer's edit (#3025).
  // A checklist row from below v336 names only its trip, and items never
  // move between checklists, so the link this device holds stands.
  if (legacyChecklistTripId(entityType, remote) != null) {
    remote = {...remote}..remove('tripId');
  }
  remote = withCurrentWireKeys(entityType, remote);
  final merged = {...local, ...remote};
  if (entityType == 'serviceSchedules' &&
      !remote.containsKey('anchorSetAt') &&
      remote.containsKey('anchorDate') &&
      remote['anchorDate'] != local['anchorDate']) {
    merged['anchorSetAt'] = null;
  }
  if (entityType == 'diveSites' &&
      !remote.containsKey('countryCode') &&
      remote.containsKey('country') &&
      remote['country'] != local['country']) {
    merged['countryCode'] = countryCodeFor(remote['country'] as String?);
  }
  if (entityType == 'divePlans' &&
      !remote.containsKey('summaryPrintedRuntimeMinutes') &&
      remote.containsKey('summaryRuntimeSeconds') &&
      remote['summaryRuntimeSeconds'] != local['summaryRuntimeSeconds']) {
    merged['summaryPrintedRuntimeMinutes'] = null;
  }
  return merged;
}
