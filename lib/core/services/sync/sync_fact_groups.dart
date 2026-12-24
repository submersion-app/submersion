/// A set of device-stamped columns that travel under their own clock rather
/// than the row's (media sync program spec 5.1). A fact is an observation a
/// device makes (an upload finished, a file was found missing), not a user
/// edit, so it must neither win the row for a stale user field nor lose to
/// one. Each group merges last-writer-wins by its own clock, and a missing
/// clock falls back to the row clock.
class SyncFactGroup {
  const SyncFactGroup({
    required this.name,
    required this.clockKey,
    required this.clockColumn,
    required this.columns,
    this.nullClockIsUnset = false,
    this.rowClockFallback = true,
    this.nullValueIsUnset = false,
    this.adoptedKey,
  });

  final String name;

  /// JSON key of the clock in a synced row, e.g. `uploadFactsHlc`.
  final String clockKey;

  /// SQL column of the clock, e.g. `upload_facts_hlc`.
  final String clockColumn;

  /// The group's fact columns, JSON key to SQL column.
  final Map<String, String> columns;

  /// Whether a clock present but null means "never written" rather than
  /// "written under the row clock".
  ///
  /// Off for media, whose rows predate their fact clocks and wrote facts
  /// through the row clock, so a null clock honestly falls back to it, and a
  /// row-clock stamp seeds the group clock. On for a diver's list
  /// arrangements (issue #3748): a row whose arrangement clock is null never
  /// had its arrangement changed under a clock, so it must lose to any
  /// arrangement change a peer made, not borrow the clock of an unrelated
  /// settings save. Only a key the side does not send at all (an older peer)
  /// still falls back to the row clock.
  final bool nullClockIsUnset;

  /// Whether a side that sends no clock key at all (a peer on an older
  /// build) is ordered by its row clock.
  ///
  /// On for groups whose columns an older build also wrote, through the row
  /// clock. Off for a group whose columns are as new as its clock (the
  /// marine life naming level, issue #5844): such a peer never wrote them,
  /// and its row clock taking the group would let this device's unchanged
  /// value beat a level chosen elsewhere before it.
  final bool rowClockFallback;

  /// Whether a null column value means "never chosen" rather than a clear.
  ///
  /// Off where an explicit null is a clear that must travel. On for a value
  /// that is never unset once chosen (the marine life naming level, issue
  /// #5844): a winning side's null then keeps this device's value, so a
  /// payload pairing a newer clock with no value never erases a choice.
  final bool nullValueIsUnset;

  /// JSON key of one of [columns] that is true when the value was carried
  /// over from an older setting rather than chosen, or null for a group
  /// with no such mark.
  ///
  /// A chosen value outranks a carried-over one whatever the clocks say,
  /// and either outranks no value at all; only between two of the same kind
  /// does the clock decide (the marine life naming level, issue #5844: a
  /// device that upgrades late must not let its old preference beat a level
  /// the diver picked on another device).
  final String? adoptedKey;

  /// The group's value columns' JSON keys: [columns] without [adoptedKey].
  Iterable<String> get valueKeys => columns.keys.where((k) => k != adoptedKey);
}

/// Which entities carry fact groups: media's device observations, and a
/// diver's list arrangements. An entity with none merges exactly as before.
abstract final class SyncFactGroups {
  static const SyncFactGroup mediaUpload = SyncFactGroup(
    name: 'upload',
    clockKey: 'uploadFactsHlc',
    clockColumn: 'upload_facts_hlc',
    columns: {
      'contentHash': 'content_hash',
      'contentSizeBytes': 'content_size_bytes',
      'remoteUploadedAt': 'remote_uploaded_at',
      'remoteThumbUploadedAt': 'remote_thumb_uploaded_at',
      'remoteCompressedUploadedAt': 'remote_compressed_uploaded_at',
      'remoteStoreId': 'remote_store_id',
      'compressedLevel': 'compressed_level',
      'compressedSizeBytes': 'compressed_size_bytes',
    },
  );

  static const SyncFactGroup mediaVerification = SyncFactGroup(
    name: 'verification',
    clockKey: 'verifyFactsHlc',
    clockColumn: 'verify_facts_hlc',
    columns: {
      'isOrphaned': 'is_orphaned',
      'lastVerifiedAt': 'last_verified_at',
    },
  );

  /// How the diver left each list (issue #3748). Not a device observation
  /// but the same need: sorting is one of the most frequent taps in the
  /// app, and stamping the settings row's clock for it would let a device
  /// holding stale settings republish them over a gradient-factor or units
  /// change made on another device. Under its own clock a sort orders only
  /// against other arrangement changes. The view modes and the group-trips
  /// toggle are in the group because the in-list toggles change them as
  /// often.
  static const SyncFactGroup diverSettingsListArrangement = SyncFactGroup(
    name: 'listArrangement',
    clockKey: 'listArrangementHlc',
    clockColumn: 'list_arrangement_hlc',
    columns: {
      'diveListSort': 'dive_list_sort',
      'divePlanListSort': 'dive_plan_list_sort',
      'tripListSort': 'trip_list_sort',
      'courseListSort': 'course_list_sort',
      'buddyListSort': 'buddy_list_sort',
      'diveCenterListSort': 'dive_center_list_sort',
      'siteListSort': 'site_list_sort',
      'certificationListSort': 'certification_list_sort',
      'equipmentListSort': 'equipment_list_sort',
      'siteListGroupBy': 'site_list_group_by',
      'certificationListGroupBy': 'certification_list_group_by',
      'buddyListGroupBy': 'buddy_list_group_by',
      'buddyPickerSort': 'buddy_picker_sort',
      'equipmentArrangement': 'equipment_arrangement',
      'equipmentGroupByLocation': 'equipment_group_by_location',
      'equipmentCollapsedGroups': 'equipment_collapsed_groups',
      'recentEquipmentColors': 'recent_equipment_colors',
      'diveListViewMode': 'dive_list_view_mode',
      'siteListViewMode': 'site_list_view_mode',
      'tripListViewMode': 'trip_list_view_mode',
      'equipmentListViewMode': 'equipment_list_view_mode',
      'buddyListViewMode': 'buddy_list_view_mode',
      'diveCenterListViewMode': 'dive_center_list_view_mode',
      'certificationListViewMode': 'certification_list_view_mode',
      'courseListViewMode': 'course_list_view_mode',
      'groupTripsInDiveList': 'group_trips_in_dive_list',
      // The diver's order of dive roles (issue #5581): dragged as often as
      // a sort is tapped while a diver arranges the list.
      'diveRoleOrder': 'dive_role_order',
    },
    nullClockIsUnset: true,
  );

  /// How readily marine life identification suggests a species (issue
  /// #5844), the diver's choice of naming level. Under the row clock a device
  /// whose row was newer for any other setting refused the older row that
  /// carried the level, while the other device kept it, so the two counted
  /// different species to review for good; and adopting a device's old level
  /// stamped the row clock, letting its stale copy of every other setting
  /// win. Under its own clock neither happens. Null is unset, and a peer that
  /// sends no clock never chose one.
  static const SyncFactGroup diverSettingsNamingLevel = SyncFactGroup(
    name: 'namingLevel',
    clockKey: 'marineLifeNamingLevelHlc',
    clockColumn: 'marine_life_naming_level_hlc',
    columns: {
      'marineLifeNamingLevel': 'marine_life_naming_level',
      'marineLifeNamingLevelAdopted': 'marine_life_naming_level_adopted',
    },
    nullClockIsUnset: true,
    rowClockFallback: false,
    nullValueIsUnset: true,
    adoptedKey: 'marineLifeNamingLevelAdopted',
  );

  /// The diver's decision on one of the marine life model's identifications
  /// (issue #4876): accepted or dismissed, the species decided, when, and a
  /// species named from the frame. A machine rewrite (a rename, a video
  /// chunk) stamps only the row clock, so a peer's newer scores never take a
  /// decision made here, and a decision never takes a peer's newer scores.
  /// Null is unset, as for list arrangements: a row the peer renamed but
  /// never decided must not borrow its newer row clock and undo a decision.
  static const SyncFactGroup identificationDecision = SyncFactGroup(
    name: 'decision',
    clockKey: 'decisionHlc',
    clockColumn: 'decision_hlc',
    columns: {
      'decision': 'decision',
      'decidedSpeciesId': 'decided_species_id',
      'decidedAt': 'decided_at',
      'claimedSpeciesId': 'claimed_species_id',
    },
    nullClockIsUnset: true,
  );

  static const Map<String, List<SyncFactGroup>> byEntity = {
    'media': [mediaUpload, mediaVerification],
    'diverSettings': [diverSettingsListArrangement, diverSettingsNamingLevel],
    'mediaIdentifications': [identificationDecision],
  };

  static List<SyncFactGroup> of(String entityType) =>
      byEntity[entityType] ?? const [];

  /// The table and key column each entity's fact groups live on. A test
  /// pins it to SyncRepository.hlcTargets, which is test-visible only.
  static const Map<String, ({String table, String pk})> tables = {
    'media': (table: 'media', pk: 'id'),
    'diverSettings': (table: 'diver_settings', pk: 'id'),
    'mediaIdentifications': (table: 'media_identifications', pk: 'id'),
  };
}

/// The resolved row and the groups the peer won.
///
/// A fact column neither side carries is ABSENT from [row], never null, so
/// a caller writing the groups back can tell "no value" from "cleared".
typedef FactResolution = ({
  Map<String, dynamic> row,
  List<SyncFactGroup> fromRemote,
});

/// A side's clock for [g]: its own group clock, else its row clock (rows
/// from an older app version, or from before the v224 rung, stamped facts
/// through the row clock).
String? _effectiveClock(Map<String, dynamic>? side, SyncFactGroup g) {
  if (side == null) return null;
  // A side that never chose a value carries no choice, so no clock either:
  // it can neither win the group nor move this device's clock on, or a later
  // real choice older than that empty clock would lose
  // (SyncFactGroup.nullValueIsUnset).
  if (g.nullValueIsUnset && g.valueKeys.every((k) => side[k] == null)) {
    return null;
  }
  final own = side[g.clockKey];
  if (own is String && own.isNotEmpty) return own;
  // Sent, and null: never written (see SyncFactGroup.nullClockIsUnset).
  if (g.nullClockIsUnset && side.containsKey(g.clockKey)) return null;
  // Not sent: a peer on an older build, which never wrote a group as new as
  // its clock (see SyncFactGroup.rowClockFallback).
  if (!g.rowClockFallback) return null;
  final row = side['hlc'];
  return row is String && row.isNotEmpty ? row : null;
}

/// How [side]'s value for [g] ranks before any clock is compared: 2 for a
/// chosen value, 1 for one carried over ([SyncFactGroup.adoptedKey]), 0 for
/// none. Every side ranks alike for a group with no adopted mark.
int _choiceRank(Map<String, dynamic>? side, SyncFactGroup g) {
  final key = g.adoptedKey;
  if (key == null || side == null) return 0;
  if (g.valueKeys.every((k) => side[k] == null)) return 0;
  final adopted = side[key];
  return adopted == true || adopted == 1 ? 1 : 2;
}

/// Whether [incoming] wins [g] over [held]: by [_choiceRank] first, then by
/// a strictly newer effective clock.
bool _winsGroup(
  Map<String, dynamic> incoming,
  Map<String, dynamic>? held,
  SyncFactGroup g,
) {
  final incomingRank = _choiceRank(incoming, g);
  final heldRank = _choiceRank(held, g);
  if (incomingRank != heldRank) return incomingRank > heldRank;
  final incomingClock = _effectiveClock(incoming, g);
  final heldClock = _effectiveClock(held, g);
  return incomingClock != null &&
      (heldClock == null || incomingClock.compareTo(heldClock) > 0);
}

/// Applies each fact group's winner onto [base], the row that won the user
/// fields (media sync program spec 5.1).
///
/// The peer wins a group only on a strictly newer effective clock (a tie is
/// the same write, so local is kept); canonical HLC strings order with
/// String.compareTo, as the export watermark does. With both clocks missing
/// the group follows [base], which is how the row merged before fact clocks.
/// The winner supplies every column of the group, explicit nulls included,
/// and its effective clock becomes the group clock, so a legacy peer's row
/// clock is remembered as the fact clock.
FactResolution mergeFactGroups({
  required String entityType,
  required Map<String, dynamic> base,
  required Map<String, dynamic>? local,
  required Map<String, dynamic> remote,
}) {
  final groups = SyncFactGroups.of(entityType);
  if (groups.isEmpty) return (row: base, fromRemote: const []);
  var row = base;
  final fromRemote = <SyncFactGroup>[];
  for (final g in groups) {
    final localClock = _effectiveClock(local, g);
    final remoteClock = _effectiveClock(remote, g);
    final Map<String, dynamic> winner;
    final String? clock;
    final rankDecides = _choiceRank(remote, g) != _choiceRank(local, g);
    if (local == null ||
        (rankDecides && _winsGroup(remote, local, g)) ||
        (!rankDecides &&
            remoteClock != null &&
            (localClock == null || remoteClock.compareTo(localClock) > 0))) {
      winner = remote;
      clock = remoteClock;
      fromRemote.add(g);
    } else if (!rankDecides && localClock == null && remoteClock == null) {
      winner = base;
      clock = null;
    } else {
      winner = local;
      clock = localClock;
    }
    // An OMITTED column is not a clear. A peer on an older build sends no
    // key for a column it does not know, and writing null for it would
    // erase a fact this device legitimately holds; an explicit null IS a
    // clear and must travel. Same distinction the row overlay makes.
    // A null that means "never chosen" keeps this device's value too
    // (SyncFactGroup.nullValueIsUnset).
    // Only when the winner holds no value at all: a winning value takes
    // its own marks with it.
    bool keepsLocal(String key) =>
        g.nullValueIsUnset &&
        g.valueKeys.every((k) => winner[k] == null) &&
        local != null &&
        local[key] != null;
    row = {
      ...row,
      for (final key in g.columns.keys)
        if (winner.containsKey(key) && !keepsLocal(key))
          key: winner[key]
        else if (local != null && local.containsKey(key))
          key: local[key],
      g.clockKey: clock,
    };
  }
  return (row: row, fromRemote: fromRemote);
}

/// [incoming] without each [SyncFactGroup.nullValueIsUnset] group it does
/// not win over [existing], the copy of the same row a wholesale apply
/// (adopt) has already taken. Adopt resolves a row by latest export wins;
/// the live merge orders such a group by its own clock instead, and a copy
/// that never chose carries no clock at all (issue #5844). Dropped, the keys
/// leave [existing]'s choice in place, so an adopting device ends where the
/// devices it joins did. With no [existing] copy, [incoming] stands as it
/// is, so a library whose only copy never chose still replaces this
/// device's value. Other groups are left alone: adopt's sequence is their
/// resolution, and their explicit nulls are clears that must land.
Map<String, dynamic> withoutOlderFactChoices(
  String entityType,
  Map<String, dynamic> incoming,
  Map<String, dynamic>? existing,
) {
  if (existing == null) return incoming;
  final dropped = <String>{};
  for (final g in SyncFactGroups.of(entityType)) {
    if (!g.nullValueIsUnset) continue;
    if (!_winsGroup(incoming, existing, g)) {
      dropped.addAll({...g.columns.keys, g.clockKey});
    }
  }
  if (dropped.isEmpty) return incoming;
  return {
    for (final e in incoming.entries)
      if (!dropped.contains(e.key)) e.key: e.value,
  };
}

/// Whether [entityType] carries a [SyncFactGroup.nullValueIsUnset] group,
/// so adopt must compare each copy with the one it already took
/// ([withoutOlderFactChoices]).
bool hasUnsetValueFactGroups(String entityType) =>
    SyncFactGroups.of(entityType).any((g) => g.nullValueIsUnset);

/// The copy among [rows] whose [g] wins over every other's, by the same rule
/// as a merge: a chosen value over a carried-over one, then the newer clock.
/// Null for an empty list. Used to keep a fact group when twin rows of one
/// record collapse (issue #5844).
Map<String, dynamic>? winningFactCopy(
  List<Map<String, dynamic>> rows,
  SyncFactGroup g,
) {
  Map<String, dynamic>? best;
  for (final row in rows) {
    if (best == null || _winsGroup(row, best, g)) best = row;
  }
  return best;
}
