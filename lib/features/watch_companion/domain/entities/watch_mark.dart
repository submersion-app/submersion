import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Which button was tapped on the watch.
enum WatchMarkAction { entered, surfaced }

/// "Entered water" or "Surfaced", tapped on the watch (issue #637), as the
/// watch sends it (wire format 1).
///
/// [at] and [fixAt] are true instants, flagged UTC. A dive stores wall
/// clock digits instead, so convert before writing one to a dive.
class WatchMark extends Equatable {
  const WatchMark({
    required this.id,
    required this.action,
    required this.at,
    this.enteredId,
    this.position,
    this.accuracyMeters,
    this.fixAt,
    this.utcOffset,
    this.diverId,
  });

  /// Made on the watch, so a mark delivered twice is applied once.
  final String id;
  final WatchMarkAction action;

  /// The moment of the tap.
  final DateTime at;

  /// For a surfacing: the entry it belongs to.
  final String? enteredId;

  /// The watch's GPS fix, when it had one.
  final GeoPoint? position;
  final double? accuracyMeters;

  /// When the fix was taken, which can differ from the tap by a minute.
  final DateTime? fixAt;

  /// How far the watch's clock was ahead of UTC at the tap. A dive is
  /// logged in the clock time of where it happened, and the phone may read
  /// the mark later, in another zone. Null from a watch that does not send
  /// it.
  final Duration? utcOffset;

  /// The diver the watch belonged to when the dive began, as the phone's
  /// own state named them to the watch. The mark is that diver's, whoever
  /// the watch has been handed to by the time it arrives. Null from a watch
  /// that was told of none.
  final String? diverId;

  /// The furthest any zone's clock is from UTC, with room to spare.
  static const _widestOffsetSeconds = 18 * 3600;

  /// The format this build reads.
  static const wireVersion = 1;

  /// Reads the watch's JSON text. Null when it is not a mark.
  static WatchMark? fromJsonString(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      return null;
    }
    return decoded is Map<String, Object?> ? fromJson(decoded) : null;
  }

  /// Reads a decoded mark. Null when it is in another format, lacks an id,
  /// an action or a time, or carries a position that is half there or off
  /// the Earth: a mark is never applied on a guess.
  static WatchMark? fromJson(Map<String, Object?> json) {
    if (json['v'] != wireVersion) return null;
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    final action = switch (json['action']) {
      'entered' => WatchMarkAction.entered,
      'surfaced' => WatchMarkAction.surfaced,
      _ => null,
    };
    final at = _instant(json['at']);
    if (action == null || at == null) return null;

    final lat = json['lat'];
    final lon = json['lon'];
    GeoPoint? position;
    if (lat != null || lon != null) {
      if (lat is! num || lon is! num) return null;
      if (!lat.isFinite || !lon.isFinite) return null;
      if (lat.abs() > 90 || lon.abs() > 180) return null;
      position = GeoPoint(lat.toDouble(), lon.toDouble());
    }
    final accuracy = json['accuracyM'];
    final enteredId = json['enteredId'];
    final diverId = json['diverId'];
    // Left out when it is no zone's offset: the mark is still good, and is
    // then read in the phone's own zone.
    final offset = json['utcOffsetS'];
    final hasOffset =
        offset is num &&
        offset.isFinite &&
        offset.abs() <= _widestOffsetSeconds;
    return WatchMark(
      id: id,
      action: action,
      at: at,
      enteredId: enteredId is String && enteredId.isNotEmpty ? enteredId : null,
      position: position,
      accuracyMeters: accuracy is num && accuracy.isFinite
          ? accuracy.toDouble()
          : null,
      fixAt: position == null ? null : _instant(json['fixAt']),
      utcOffset: hasOffset ? Duration(seconds: offset.round()) : null,
      diverId: diverId is String && diverId.isNotEmpty ? diverId : null,
    );
  }

  /// An instant sent as milliseconds since 1970.
  static DateTime? _instant(Object? value) {
    if (value is! num || !value.isFinite) return null;
    return DateTime.fromMillisecondsSinceEpoch(value.round(), isUtc: true);
  }

  @override
  List<Object?> get props => [
    id,
    action,
    at,
    enteredId,
    position,
    accuracyMeters,
    fixAt,
    utcOffset,
    diverId,
  ];
}
