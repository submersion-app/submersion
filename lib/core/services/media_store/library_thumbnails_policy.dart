import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';

/// Whether photo library items keep only a thumbnail in the media store
/// (issue #5815), one value for each kind of library, stored in the synced
/// `settings` key-value table.
///
/// Synced like the upload quality levels: it decides which bytes
/// the store holds, so every device has to agree. A device shows and sets
/// only its own library's value.
class LibraryThumbnailsPolicy {
  LibraryThumbnailsPolicy({
    AppSettingsRepository? settings,
    Future<String?> Function()? deviceId,
    PhotoLibraryKind? library,
  }) : _settings = settings ?? AppSettingsRepository(),
       _deviceId = deviceId,
       _library = library;

  static const String appleKey = 'media_library_thumbnails_only_apple';
  static const String androidKey = 'media_library_thumbnails_only_android';

  final AppSettingsRepository _settings;
  final Future<String?> Function()? _deviceId;
  final PhotoLibraryKind? _library;

  static String _keyOf(PhotoLibraryKind kind) => switch (kind) {
    PhotoLibraryKind.apple => appleKey,
    PhotoLibraryKind.android => androidKey,
  };

  /// Never throws: a value that cannot be read is off, so an unreadable
  /// database uploads the original rather than leaving only a thumbnail.
  Future<bool> isOn(PhotoLibraryKind kind) async {
    try {
      return await _settings.getRawSetting(_keyOf(kind)) == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> set(PhotoLibraryKind kind, bool value) =>
      _settings.setRawSetting(_keyOf(kind), value ? 'true' : 'false');

  /// When the value for this device's own library was last set, here or on
  /// another device. Null when it never was, or there is no library.
  Future<DateTime?> ownChangedAt() async {
    final kind = _library;
    return kind == null ? null : _settings.getSettingChangedAt(_keyOf(kind));
  }

  /// Both values as this device applies them.
  Future<LibraryThumbnailRule> rule() async => LibraryThumbnailRule(
    apple: await isOn(PhotoLibraryKind.apple),
    android: await isOn(PhotoLibraryKind.android),
    deviceId: await _readDeviceId(),
    library: _library,
  );

  Future<String?> _readDeviceId() async {
    try {
      return await _deviceId?.call();
    } catch (_) {
      return null;
    }
  }
}
