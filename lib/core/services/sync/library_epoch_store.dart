import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/sync/library_epoch.dart';

/// The files a whole re-read was refused over, by name, each with what the
/// store said of it (see [LibraryEpochStore.refusedRead]).
typedef LibraryRefusedRead = ({DateTime at, Map<String, String> files});

/// SharedPreferences persistence for the library epoch protocol.
///
/// Three records, all deliberately OUTSIDE the database:
/// - the last-accepted marker mirror: the database copy rewinds on restore,
///   the mirror survives and re-anchors it (same pattern as the device-id
///   sentinel in SyncInitializer);
/// - the pending-replace intent: a Replace restore's cloud side must retry
///   until it lands, across restarts, while merging stays fenced off;
/// - the files a view-only browser found damaged ([refusedRead]).
class LibraryEpochStore {
  static const _lastAcceptedMarkerKey = 'sync_last_accepted_epoch_marker';
  static const _pendingReplaceKey = 'sync_pending_replace_marker';
  static const _refusedReadKey = 'sync_view_only_refused_read';

  final SharedPreferences _prefs;

  LibraryEpochStore(this._prefs);

  LibraryEpochMarker? get lastAcceptedMarker =>
      _decode(_prefs.getString(_lastAcceptedMarkerKey));

  String? get lastAcceptedEpochId => lastAcceptedMarker?.epochId;

  Future<void> setLastAccepted(LibraryEpochMarker? marker) async {
    if (marker == null) {
      await _prefs.remove(_lastAcceptedMarkerKey);
    } else {
      await _prefs.setString(
        _lastAcceptedMarkerKey,
        jsonEncode(marker.toJson()),
      );
    }
  }

  LibraryEpochMarker? get pendingReplace =>
      _decode(_prefs.getString(_pendingReplaceKey));

  Future<void> setPendingReplace(LibraryEpochMarker marker) async {
    await _prefs.setString(_pendingReplaceKey, jsonEncode(marker.toJson()));
  }

  Future<void> clearPendingReplace() async {
    await _prefs.remove(_pendingReplaceKey);
  }

  /// What a view-only browser (issue #4165) could not use when it last read
  /// the whole library again. It is a download of the whole library, so it
  /// is not repeated at every update while the same files are in the way.
  LibraryRefusedRead? get refusedRead {
    final raw = _prefs.getString(_refusedReadKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return (
        at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
        files: (json['files'] as Map<String, dynamic>).cast<String, String>(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Null forgets it, so that the next update reads again.
  Future<void> setRefusedRead(LibraryRefusedRead? refused) async {
    if (refused == null) {
      await _prefs.remove(_refusedReadKey);
    } else {
      await _prefs.setString(
        _refusedReadKey,
        jsonEncode({
          'at': refused.at.millisecondsSinceEpoch,
          'files': refused.files,
        }),
      );
    }
  }

  /// Wipe every record. Used by the comprehensive local sync repair: the
  /// last-accepted marker is the only local sync state a DB reset does not
  /// touch (it lives in SharedPreferences), so a wedge that survives Reset
  /// needs this cleared for a true reinstall-equivalent.
  Future<void> clear() async {
    await _prefs.remove(_lastAcceptedMarkerKey);
    await _prefs.remove(_pendingReplaceKey);
    await _prefs.remove(_refusedReadKey);
  }

  LibraryEpochMarker? _decode(String? raw) {
    if (raw == null) return null;
    try {
      return LibraryEpochMarker.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }
}
