import 'package:flutter/services.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';

/// Whether this device can show the app's Live Activity.
enum LiveActivitySupport {
  /// Not an iPhone on iOS 16.2 or an iPad on iPadOS 17, or later.
  unsupported,

  /// Turned off for the app in iOS Settings.
  offInSettings,
  on,
}

/// Hands the surface status to the iOS widget and Live Activity. A failure is
/// logged and answered as nothing there: showing it outside the app is an
/// extra, and never a reason to interrupt the diver.
abstract interface class SurfaceStatusBridge {
  /// Gives the widget its content. False when iOS did not take it.
  Future<bool> publish(String payload);

  Future<LiveActivitySupport> support();

  Future<LiveActivityPresence> presence();

  /// Starts the Live Activity. False when iOS did not. Past [staleAt] it says
  /// the restriction is over, without the app running.
  Future<bool> start(String payload, {DateTime? staleAt});

  Future<void> update(String payload, {DateTime? staleAt});

  Future<void> end();
}

/// [SurfaceStatusBridge] over the app's own channel
/// (`SurfaceStatusHandler.swift`). Makes no call off iOS.
class MethodChannelSurfaceStatusBridge implements SurfaceStatusBridge {
  MethodChannelSurfaceStatusBridge({bool? isPlatformSupported})
    : _isPlatformSupported = isPlatformSupported;

  static const String channelName = 'app.submersion/surface_status';
  static const _channel = MethodChannel(channelName);
  static final _log = LoggerService.forClass(MethodChannelSurfaceStatusBridge);

  final bool? _isPlatformSupported;

  /// The calls that failed last time. They are made again at every check, and
  /// logged only the first time in a row.
  final _failing = <String>{};

  @override
  Future<bool> publish(String payload) async =>
      await _call<bool>('publish', {'payload': payload}) ?? false;

  @override
  Future<LiveActivitySupport> support() async =>
      LiveActivitySupport.values.asNameMap()[await _call<String>('support')] ??
      LiveActivitySupport.unsupported;

  @override
  Future<LiveActivityPresence> presence() async =>
      LiveActivityPresence.values.asNameMap()[await _call<String>(
        'presence',
      )] ??
      LiveActivityPresence.none;

  @override
  Future<bool> start(String payload, {DateTime? staleAt}) async =>
      await _call<bool>('start', _content(payload, staleAt)) ?? false;

  @override
  Future<void> update(String payload, {DateTime? staleAt}) =>
      _call<void>('update', _content(payload, staleAt));

  @override
  Future<void> end() => _call<void>('end');

  static Map<String, Object?> _content(String payload, DateTime? staleAt) => {
    'payload': payload,
    'staleAtMs': staleAt?.millisecondsSinceEpoch,
  };

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    if (!(_isPlatformSupported ?? HostPlatform.isIOS)) return null;
    try {
      final answer = await _channel.invokeMethod<T>(method, arguments);
      _failing.remove(method);
      return answer;
    } on PlatformException catch (e, stackTrace) {
      if (!_failing.add(method)) return null;
      _log.warning(
        'iOS refused $method for the surface status',
        error: e,
        stackTrace: stackTrace,
      );
    } on MissingPluginException catch (e) {
      if (!_failing.add(method)) return null;
      _log.warning('No handler for the surface status', error: e);
    }
    return null;
  }
}
