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
}

final offlineCopiesPoliciesProvider = Provider<OfflineCopiesPolicies>(
  (ref) => OfflineCopiesPolicies(),
);
