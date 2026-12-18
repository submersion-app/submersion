import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';

/// A USB download cable that was plugged in and opened the app (issue
/// #5689).
@immutable
class AttachedDiveCable {
  const AttachedDiveCable({
    required this.vendorId,
    required this.productId,
    this.productName,
    this.attachId,
  });

  final int vendorId;
  final int productId;

  /// The name the cable reports, when it reports one.
  final String? productName;

  /// Which attach this is, as the Android handler numbers them, so the
  /// handler forgets this cable once its screen opened and not a later one.
  final int? attachId;

  /// The cable as the Android channel sends it; null for anything else.
  static AttachedDiveCable? fromChannel(Object? value) {
    if (value is! Map) return null;
    final vendorId = value['vendorId'];
    final productId = value['productId'];
    if (vendorId is! int || productId is! int) return null;
    final name = value['productName'];
    final attachId = value['attachId'];
    return AttachedDiveCable(
      vendorId: vendorId,
      productId: productId,
      productName: name is String && name.trim().isNotEmpty ? name : null,
      attachId: attachId is int ? attachId : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AttachedDiveCable &&
      other.vendorId == vendorId &&
      other.productId == productId &&
      other.productName == productName &&
      other.attachId == attachId;

  @override
  int get hashCode => Object.hash(vendorId, productId, productName, attachId);

  @override
  String toString() =>
      'AttachedDiveCable(${_hex(vendorId)}:${_hex(productId)}'
      '${productName == null ? '' : ' $productName'})';

  static String _hex(int v) => '0x${v.toRadixString(16).padLeft(4, '0')}';
}

/// Where plugged-in download cables come from. An interface so tests never
/// open the platform channel.
abstract interface class DiveCableAttachSource {
  /// Each cable that opened the app: the one waiting when this is listened
  /// to (it launched the app, or arrived before the app root listened),
  /// then any plugged in while it runs. One listener at a time.
  Stream<AttachedDiveCable> get attached;

  /// The screen for [cable] was opened: it no longer waits for the next
  /// listener, as it does across a restart of the app root.
  void opened(AttachedDiveCable cable);
}

/// Platforms where a plugged-in cable cannot open the app, and tests.
class NoDiveCableAttach implements DiveCableAttachSource {
  const NoDiveCableAttach();

  @override
  Stream<AttachedDiveCable> get attached =>
      const Stream<AttachedDiveCable>.empty();

  @override
  void opened(AttachedDiveCable cable) {}
}

final _log = LoggerService.forClass(MethodChannelDiveCableAttachSource);

/// Android: `DiveCableAttachHandler` in the app module, fed by the
/// USB_DEVICE_ATTACHED intent filter.
class MethodChannelDiveCableAttachSource implements DiveCableAttachSource {
  MethodChannelDiveCableAttachSource([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'app.submersion/dive_cable_attach';

  final MethodChannel _channel;
  StreamController<AttachedDiveCable>? _controller;

  @override
  Stream<AttachedDiveCable> get attached {
    final controller = _controller ??= StreamController<AttachedDiveCable>(
      onListen: _connect,
      onCancel: () {
        _channel.setMethodCallHandler(null);
        _controller = null;
      },
    );
    return controller.stream;
  }

  void _connect() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'cableAttached') return;
      _emit(call.arguments);
    });
    unawaited(_takePendingCable());
  }

  @override
  void opened(AttachedDiveCable cable) {
    final attachId = cable.attachId;
    if (attachId == null) return;
    unawaited(_markOpened(attachId));
  }

  Future<void> _markOpened(int attachId) async {
    try {
      await _channel.invokeMethod<void>('cableOpened', {'attachId': attachId});
    } on MissingPluginException {
      // An engine without the activity's handler (a background isolate).
    } on PlatformException catch (e, stackTrace) {
      _log.warning(
        'The opened cable could not be released',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// The cable still waiting in the handler: it launched the app, arrived
  /// before this listened, or was not opened before the app root restarted.
  Future<void> _takePendingCable() async {
    try {
      _emit(await _channel.invokeMethod<Object?>('pendingCable'));
    } on MissingPluginException {
      // An engine without the activity's handler (a background isolate).
    } on PlatformException catch (e, stackTrace) {
      _log.warning(
        'The cable that opened the app could not be read',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void _emit(Object? value) {
    final cable = AttachedDiveCable.fromChannel(value);
    if (cable == null) return;
    _controller?.add(cable);
  }
}

/// Android only: no other platform lets a plugged-in serial cable open an
/// app (see docs/design/findings/2026-12-13-dive-cable-attach-platforms.md).
final diveCableAttachSourceProvider = Provider<DiveCableAttachSource>((ref) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return const NoDiveCableAttach();
  }
  return MethodChannelDiveCableAttachSource();
});
