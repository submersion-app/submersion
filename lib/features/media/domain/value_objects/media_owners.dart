import 'package:equatable/equatable.dart';

/// A kind of record a photo or video can belong to (issue #5272).
enum MediaOwnerKind {
  dive,
  site,
  trip,
  equipment,
  diveCenter;

  /// The name in link ids and persisted data; never rename.
  String get storage => name;

  /// The column of `media_owner_links` that names this kind's record.
  String get column => switch (this) {
    MediaOwnerKind.dive => 'dive_id',
    MediaOwnerKind.site => 'site_id',
    MediaOwnerKind.trip => 'trip_id',
    MediaOwnerKind.equipment => 'equipment_id',
    MediaOwnerKind.diveCenter => 'dive_center_id',
  };
}

/// One record a photo or video belongs to.
class MediaOwnerRef extends Equatable {
  final MediaOwnerKind kind;
  final String id;

  const MediaOwnerRef(this.kind, this.id);

  @override
  List<Object?> get props => [kind, id];

  @override
  String toString() => '${kind.storage}:$id';
}

/// Every record a photo or video belongs to, in the order the links were
/// made (issue #5272). Immutable; each change returns a new value.
///
/// A photo never belongs to a dive and a trip at once: the trip only shows
/// what belongs to none of its dives, so adding a dive drops trip refs.
class MediaOwners extends Equatable {
  final List<MediaOwnerRef> refs;

  const MediaOwners(this.refs);

  static const none = MediaOwners([]);

  /// At most one ref per kind, from the single owner fields a caller
  /// knows, in kind order.
  factory MediaOwners.fromColumns({
    String? diveId,
    String? siteId,
    String? tripId,
    String? equipmentId,
    String? diveCenterId,
  }) => MediaOwners([
    if (diveId != null) MediaOwnerRef(MediaOwnerKind.dive, diveId),
    if (siteId != null) MediaOwnerRef(MediaOwnerKind.site, siteId),
    if (tripId != null && diveId == null)
      MediaOwnerRef(MediaOwnerKind.trip, tripId),
    if (equipmentId != null)
      MediaOwnerRef(MediaOwnerKind.equipment, equipmentId),
    if (diveCenterId != null)
      MediaOwnerRef(MediaOwnerKind.diveCenter, diveCenterId),
  ]);

  bool get isEmpty => refs.isEmpty;
  bool get isNotEmpty => refs.isNotEmpty;
  int get length => refs.length;

  bool has(MediaOwnerRef ref) => refs.contains(ref);

  /// The ids of [kind]'s records, oldest link first.
  List<String> idsOf(MediaOwnerKind kind) => [
    for (final r in refs)
      if (r.kind == kind) r.id,
  ];

  /// The oldest link of [kind], or null.
  String? firstOf(MediaOwnerKind kind) {
    for (final r in refs) {
      if (r.kind == kind) return r.id;
    }
    return null;
  }

  /// With [ref] added last; a dive drops every trip ref.
  MediaOwners adding(MediaOwnerRef ref) {
    if (has(ref)) return this;
    return MediaOwners([
      for (final r in refs)
        if (!(ref.kind == MediaOwnerKind.dive && r.kind == MediaOwnerKind.trip))
          r,
      ref,
    ]);
  }

  MediaOwners removing(MediaOwnerRef ref) => MediaOwners([
    for (final r in refs)
      if (r != ref) r,
  ]);

  /// With every [kind] ref replaced by [id] (none when null). Setting a
  /// dive drops trip refs, as [adding] does.
  MediaOwners replacingKind(MediaOwnerKind kind, String? id) {
    final kept = MediaOwners([
      for (final r in refs)
        if (r.kind != kind) r,
    ]);
    return id == null ? kept : kept.adding(MediaOwnerRef(kind, id));
  }

  @override
  List<Object?> get props => [refs];
}
