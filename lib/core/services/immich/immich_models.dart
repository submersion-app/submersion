import 'package:submersion/core/util/wall_clock_utc.dart';

/// The Immich user an API key belongs to.
class ImmichUser {
  const ImmichUser({required this.id, required this.name, required this.email});

  final String id;
  final String name;
  final String email;

  /// The name, or the email when the name is blank.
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

/// An album the user owns or that was shared with the user.
class ImmichAlbum {
  const ImmichAlbum({required this.id, required this.name, this.ownerId});

  final String id;
  final String name;

  /// The id of the user who owns the album; null when the server omits it.
  final String? ownerId;

  static ImmichAlbum? fromJson(Object? json) => switch (json) {
    {'id': final String id} => ImmichAlbum(
      id: id,
      name: json['albumName'] as String? ?? '',
      ownerId: json['ownerId'] as String?,
    ),
    _ => null,
  };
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
  });

  final String id;
  final bool isVideo;
  final String originalFileName;

  /// Capture time from Immich `localDateTime`: the camera's wall clock,
  /// stored wall-clock-as-UTC like dive times.
  final DateTime takenAt;

  /// Pixel size; null when Immich does not know it.
  final int? width;
  final int? height;
  final double? latitude;
  final double? longitude;

  /// Video length; null for photos and unknown lengths.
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
