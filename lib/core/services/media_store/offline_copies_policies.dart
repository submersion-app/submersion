import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which media this device keeps offline copies of (issue #5443).
///
/// Device-local, in SharedPreferences like [MediaStorePolicies]: they decide
/// what this device downloads and stores, so they must not reach another
/// device by sync or ride a database restore. All off by default.
class OfflineCopiesPolicies {
  OfflineCopiesPolicies({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String keepVideosKey = 'media_keep_videos';
  static const String keepPhotosKey = 'media_keep_photos';

  /// Separate from the upload cellular switches: spending download data is a
  /// different choice.
  static const String useCellularKey = 'media_keep_on_cellular';

  /// The most the kept copies may take, in bytes; absent for no limit.
  static const String limitBytesKey = 'media_keep_limit_bytes';

  Future<SharedPreferences> get _resolved async =>
      _prefs ?? await SharedPreferences.getInstance();

  Future<bool> keepVideos() async =>
      (await _resolved).getBool(keepVideosKey) ?? false;

  Future<void> setKeepVideos(bool value) async =>
      (await _resolved).setBool(keepVideosKey, value);

  Future<bool> keepPhotos() async =>
      (await _resolved).getBool(keepPhotosKey) ?? false;

  Future<void> setKeepPhotos(bool value) async =>
      (await _resolved).setBool(keepPhotosKey, value);

  Future<bool> useCellular() async =>
      (await _resolved).getBool(useCellularKey) ?? false;

  Future<void> setUseCellular(bool value) async =>
      (await _resolved).setBool(useCellularKey, value);

  /// The storage limit on kept copies, or null for none. A stored value that
  /// is not positive reads as none, so it can never remove every copy.
  Future<int?> limitBytes() async {
    final bytes = (await _resolved).getInt(limitBytesKey);
    return bytes != null && bytes > 0 ? bytes : null;
  }

  /// Sets the storage limit; null removes it.
  Future<void> setLimitBytes(int? bytes) async {
    final prefs = await _resolved;
    if (bytes == null || bytes <= 0) {
      await prefs.remove(limitBytesKey);
    } else {
      await prefs.setInt(limitBytesKey, bytes);
    }
  }
}

final offlineCopiesPoliciesProvider = Provider<OfflineCopiesPolicies>(
  (ref) => OfflineCopiesPolicies(),
);
