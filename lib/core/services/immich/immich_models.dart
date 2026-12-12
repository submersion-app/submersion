import 'package:submersion/core/util/wall_clock_utc.dart';

/// The Immich user an API key belongs to.
class ImmichUser {
  const ImmichUser({required this.id, required this.name, required this.email});

  final String id;
  final String name;
  final String email;

  String get displayName => name.trim().isNotEmpty ? name : email;

  static ImmichUser? fromJson(Object? json) => switch (json) {
    {'id': final String id} => ImmichUser(
      id: id,
      name: json['name'] as String? ?? '',
      email: json['email'] as String? ?? '',
    ),
    _ => null,
  };
}

/// An album shared with the user, or shared by the user.
class ImmichAlbum {
  const ImmichAlbum({required this.id, this.ownerId, this.name = ''});

  final String id;

  /// Empty when the server omits it.
  final String name;

  /// Null when the server omits it.
  final String? ownerId;

  static ImmichAlbum? fromJson(Object? json) => switch (json) {
    {'id': final String id} => ImmichAlbum(
      id: id,
      ownerId: json['ownerId'] as String?,
      name: json['albumName'] as String? ?? '',
    ),
    _ => null,
  };
}

/// A user who shares their whole library with the signed-in user (Immich
/// partner sharing).
class ImmichPartner {
  const ImmichPartner({
    required this.id,
    required this.name,
    required this.inTimeline,
  });

  final String id;
  final String name;

  /// Whether the signed-in user shows this partner's photos in their
  /// timeline: only then does Immich's search return them.
  final bool inTimeline;

  static ImmichPartner? fromJson(Object? json) {
    if (json case {'id': final String id}) {
      final name = json['name'];
      final email = json['email'];
      return ImmichPartner(
        id: id,
        name: name is String && name.isNotEmpty
            ? name
            : (email is String ? email : ''),
        inTimeline: json['inTimeline'] == true,
      );
    }
    return null;
  }
}

/// One photo or video on an Immich server.
class ImmichAsset {
  const ImmichAsset({
    required this.id,
    required this.isVideo,
    required this.originalFileName,
    required this.takenAt,
    this.width,
    this.height,
    this.latitude,
    this.longitude,
    this.duration,
    this.ownerId,
  });

  final String id;
  final bool isVideo;

  /// The user whose library holds the asset: the signed-in user, or a
  /// partner who shares their library with them.
  final String? ownerId;
  final String originalFileName;

  /// Immich `localDateTime`: the camera's wall clock, stored as UTC like
  /// dive times.
  final DateTime takenAt;

  /// Pixel size; null when Immich does not know it.
  final int? width;
  final int? height;
  final double? latitude;
  final double? longitude;

  final Duration? duration;

  /// Null when [json] lacks an id, a known type or a readable capture time.
  static ImmichAsset? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'type': final String type,
      'localDateTime': final String local,
    }) {
      final takenAt = parseExternalDateAsWallClockUtc(local);
      if (takenAt == null || (type != 'IMAGE' && type != 'VIDEO')) return null;
      final exif = json['exifInfo'];
      final exifMap = exif is Map<String, Object?> ? exif : const {};
      return ImmichAsset(
        id: id,
        isVideo: type == 'VIDEO',
        originalFileName: json['originalFileName'] as String? ?? '',
        takenAt: takenAt,
        width: _int(exifMap['exifImageWidth']) ?? _int(json['width']),
        height: _int(exifMap['exifImageHeight']) ?? _int(json['height']),
        latitude: (exifMap['latitude'] as num?)?.toDouble(),
        longitude: (exifMap['longitude'] as num?)?.toDouble(),
        duration: parseImmichDuration(json['duration']),
        ownerId: json['ownerId'] as String?,
      );
    }
    return null;
  }

  static int? _int(Object? value) => (value as num?)?.toInt();
}

/// Parses Immich's "h:mm:ss.ffffff" duration. Null for zero, which Immich
/// reports for photos, and for anything unreadable.
Duration? parseImmichDuration(Object? raw) {
  if (raw is! String) return null;
  final parts = raw.split(':');
  if (parts.length != 3) return null;
  final hours = int.tryParse(parts[0]);
  final minutes = int.tryParse(parts[1]);
  final seconds = double.tryParse(parts[2]);
  if (hours == null || minutes == null || seconds == null) return null;
  final duration = Duration(
    hours: hours,
    minutes: minutes,
    microseconds: (seconds * Duration.microsecondsPerSecond).round(),
  );
  return duration == Duration.zero ? null : duration;
}
