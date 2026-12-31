import 'package:equatable/equatable.dart';

/// The entity a photo-picker session attaches its media to.
///
/// The picker's Gallery tab hands its selection back to the caller, which
/// decides where the rows go. The Files and URL tabs do not: they write rows
/// themselves, so they have to be told what to link those rows to. Before
/// this type existed they were told only a `diveId`, which is why a session
/// opened from a dive site had no reachable commit path at all (issue #1098)
/// - the Files tab's button was gated on the dive matcher having produced a
/// group, and a site can never produce one.
///
/// A sealed hierarchy rather than two nullable ids: a session attaches to a
/// dive or to a site, never both, and `switch` over it is exhaustive so the
/// analyzer flags any new decision point that forgets one of the two.
///
/// A null target (no instance at all) means the session has no owning entity
/// - the library importer - where date-based dive matching is the only thing
/// that can assign one.
sealed class MediaAttachTarget extends Equatable {
  const MediaAttachTarget();

  /// Whether the session owns every picked file outright, with no dive
  /// matching: a site, a gear item or a dive center. Only a dive session
  /// matches by date.
  ///
  /// An exhaustive switch, like every other decision on the target, so a new
  /// target type is a compile error here rather than a silent default.
  bool get ownsEveryFile => switch (this) {
    DiveAttachTarget() => false,
    SiteAttachTarget() ||
    TripAttachTarget() ||
    EquipmentAttachTarget() ||
    DiveCenterAttachTarget() ||
    UnplacedAttachTarget() => true,
  };

  @override
  bool get stringify => true;
}

/// Media picked in this session belongs to one dive.
final class DiveAttachTarget extends MediaAttachTarget {
  const DiveAttachTarget(this.diveId);

  final String diveId;

  @override
  List<Object?> get props => [diveId];
}

/// Media picked in this session belongs to one dive site, as a direct
/// attachment.
///
/// Dive matching is meaningless here: a site has no time window, and a photo
/// that happens to fall inside some unrelated dive's window would land on
/// that dive rather than on the site the user was looking at.
final class SiteAttachTarget extends MediaAttachTarget {
  const SiteAttachTarget(this.siteId);

  final String siteId;

  @override
  List<Object?> get props => [siteId];
}

/// Media picked in this session belongs to one trip itself, with no dive
/// (issue #1746): dinner with buddies, the boat ride out. Like a site, a
/// trip is not matched by date: the diver picked these photos for the trip.
final class TripAttachTarget extends MediaAttachTarget {
  const TripAttachTarget(this.tripId);

  final String tripId;

  @override
  List<Object?> get props => [tripId];
}

/// Media the diver keeps in the library with no dive, site or gear (issue
/// #5122): a clip with no logged dive, kept so its species can be
/// identified. Rows go in with `retain_in_library` set, which keeps them
/// out of the orphan sweep and through the delete cascades. Nothing is
/// matched to dives.
final class UnplacedAttachTarget extends MediaAttachTarget {
  const UnplacedAttachTarget();

  @override
  List<Object?> get props => const [];
}

/// Media picked in this session are photos of one gear item (issue #3355),
/// backing up check-in [observationId] when it is set. Like a site, a gear
/// item has no time window, so nothing is matched to dives.
final class EquipmentAttachTarget extends MediaAttachTarget {
  const EquipmentAttachTarget(this.equipmentId, {this.observationId});

  final String equipmentId;
  final String? observationId;

  @override
  List<Object?> get props => [equipmentId, observationId];
}

/// Media picked in this session are photos of one dive center (issue
/// #1744): the shop, the boats, the team. Like a gear item, a center has no
/// time window, so nothing is matched to dives. Every pick is a link to the
/// original, never a copy.
final class DiveCenterAttachTarget extends MediaAttachTarget {
  const DiveCenterAttachTarget(this.diveCenterId);

  final String diveCenterId;

  @override
  List<Object?> get props => [diveCenterId];
}
