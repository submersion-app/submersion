import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/device_storage_ffi.dart';

const _log = LoggerService('deviceStorage');

/// How this platform answers storage questions.
enum DeviceStorageHost {
  /// iOS and macOS: the `app.submersion/device_storage` channel.
  apple,

  /// Android: the channel for free space; backup rules in XML.
  android,

  /// Linux and Windows: FFI for free space, no backup to opt out of.
  ffi,

  /// The browser: nothing to ask.
  web;

  static DeviceStorageHost get current {
    if (HostPlatform.isWeb) return web;
    if (HostPlatform.isApple) return apple;
    if (HostPlatform.isAndroid) return android;
    return ffi;
  }
}

/// Free space on a volume, and keeping a directory out of device backups.
///
/// Used by the offline copies keeper (issue #5443), which must leave room on
/// the device and must not push gigabytes of video into an iCloud backup.
class DeviceStorageService {
  DeviceStorageService({
    DeviceStorageHost? host,
    ({int free, int total})? Function(String path)? ffiSpace,
  }) : _host = host ?? DeviceStorageHost.current,
       _ffiSpace = ffiSpace ?? readFfiSpace;

  static const _channel = MethodChannel('app.submersion/device_storage');

  final DeviceStorageHost _host;
  final ({int free, int total})? Function(String path) _ffiSpace;

  /// Free and total bytes of the volume holding [path], or null when the
  /// platform cannot say.
  Future<({int free, int total})?> space(String path) async {
    switch (_host) {
      case DeviceStorageHost.web:
        return null;
      case DeviceStorageHost.ffi:
        return _ffiSpace(path);
      case DeviceStorageHost.apple:
      case DeviceStorageHost.android:
        try {
          final answer = await _channel.invokeMapMethod<String, Object?>(
            'space',
            {'path': path},
          );
          final free = answer?['free'];
          final total = answer?['total'];
          if (free is! int || total is! int) return null;
          return (free: free, total: total);
        } on PlatformException catch (e) {
          _log.warning('Could not read free space', error: e);
          return null;
        } on MissingPluginException {
          return null;
        }
    }
  }

  /// Keeps [directory] out of device backups. Only Apple needs a call:
  /// Android excludes it in its backup rules, and desktops have no backup
  /// the app takes part in. Never throws.
  Future<void> excludeFromBackup(String directory) async {
    if (_host != DeviceStorageHost.apple) return;
    try {
      await _channel.invokeMethod<void>('excludeFromBackup', {
        'path': directory,
      });
    } on PlatformException catch (e) {
      _log.warning('Could not exclude "$directory" from backup', error: e);
    } on MissingPluginException {
      return;
    }
  }
}

final deviceStorageServiceProvider = Provider<DeviceStorageService>(
  (ref) => DeviceStorageService(),
);
