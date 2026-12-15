import 'package:submersion/core/util/wall_clock_utc.dart';

// The parsers read each field by type and treat one of another type as
// missing: a cast would throw a TypeError, which callers catching
// exceptions do not catch, from one odd field of a server's answer.

String? _string(Object? value) => value is String ? value : null;

double? _double(Object? value) => value is num ? value.toDouble() : null;

int? _int(Object? value) => value is num ? value.toInt() : null;

/// EXIF orientations that turn the picture a quarter (5 to 8), and the
/// degrees Immich writes for some files instead.
const Set<String> _quarterTurns = {'5', '6', '7', '8', '90', '-90'};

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
      name: _string(json['name']) ?? '',
      email: _string(json['email']) ?? '',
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
      ownerId: _string(json['ownerId']),
      name: _string(json['albumName']) ?? '',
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
      final exifMap = exif is Map ? exif : const {};
      // EXIF sizes are the sensor's: a photo the camera held upright is
      // turned a quarter by its orientation, and shows them swapped.
      final turned = _quarterTurns.contains('${exifMap['orientation']}');
      final exifWidth = _int(exifMap['exifImageWidth']);
      final exifHeight = _int(exifMap['exifImageHeight']);
      // One source's pair, or the other's: half of each is no size at all.
      final (width, height) = exifWidth != null && exifHeight != null
          ? (turned ? (exifHeight, exifWidth) : (exifWidth, exifHeight))
          : (_int(json['width']), _int(json['height']));
      return ImmichAsset(
        id: id,
        isVideo: type == 'VIDEO',
        originalFileName: _string(json['originalFileName']) ?? '',
        takenAt: takenAt,
        width: width,
        height: height,
        latitude: _double(exifMap['latitude']),
        longitude: _double(exifMap['longitude']),
        duration: parseImmichDuration(json['duration']),
        ownerId: _string(json['ownerId']),
      );
    }
    return null;
  }
}

/// Parses Immich's "h:mm:ss.ffffff" duration. Null for zero, which Immich
/// reports for photos, and for anything unreadable: a negative part, or
/// seconds that are not a finite number (`double.tryParse` reads "NaN" and
/// "Infinity", and rounding either throws an Error).
Duration? parseImmichDuration(Object? raw) {
  if (raw is! String) return null;
  final parts = raw.split(':');
  if (parts.length != 3) return null;
  final hours = int.tryParse(parts[0]);
  final minutes = int.tryParse(parts[1]);
  final seconds = double.tryParse(parts[2]);
  if (hours == null || minutes == null || seconds == null) return null;
  if (hours < 0 || minutes < 0 || !seconds.isFinite || seconds < 0) {
    return null;
  }
  final duration = Duration(
    hours: hours,
    minutes: minutes,
    microseconds: (seconds * Duration.microsecondsPerSecond).round(),
  );
  return duration == Duration.zero ? null : duration;
}
