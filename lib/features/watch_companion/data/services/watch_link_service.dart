import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_phone_state.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_site_catalog.dart';

/// Whether this phone has a watch the app can talk to.
class WatchLinkStatus extends Equatable {
  const WatchLinkStatus({
    required this.supported,
    required this.paired,
    required this.appInstalled,
  });

  /// No watch link on this device at all.
  static const unsupported = WatchLinkStatus(
    supported: false,
    paired: false,
    appInstalled: false,
  );

  /// The system can pair a watch with this phone.
  final bool supported;

  /// A watch is paired.
  final bool paired;

  /// The Submersion watch app is on that watch.
  final bool appInstalled;

  @override
  List<Object?> get props => [supported, paired, appInstalled];
}

/// The phone's end of the link to the watch app (issue #637).
abstract class WatchLinkService {
  Future<WatchLinkStatus> status();

  /// Fires when a watch is paired or unpaired, or the watch app is installed
  /// or removed.
  Stream<WatchLinkStatus> get statusChanges;

  /// Replaces what the watch knows. Only the latest state is kept, so one
  /// sent while the watch is out of reach is not queued behind older ones.
  Future<void> pushState(WatchPhoneState state);

  /// Queues the site list for the watch.
  Future<void> sendSites(WatchSiteCatalog catalog);

  /// The marks the watch sent that have not been acknowledged, oldest first.
  Future<List<WatchMark>> pendingMarks();

  /// Tells the native side the marks [ids] are applied, so it drops them.
  Future<void> ackMarks(List<String> ids);

  /// Fires when a mark arrives, or the watch asks for the site list.
  Stream<void> get inboxChanges;

  /// Whether the watch asked for the site list since this was last called.
  Future<bool> takeSitesRequest();

  void dispose();
}

/// [WatchLinkService] over the `app.submersion/watch_link` channel, which
/// `WatchLinkHandler.swift` serves on iOS.
///
/// One method channel both ways. Dart calls `status`, `pushState`,
/// `sendSites`, `pendingMarks`, `ackMarks` and `takeSitesRequest`; native
/// calls `onStatus` with the status map and `onInbox` with nothing.
class MethodChannelWatchLinkService implements WatchLinkService {
  MethodChannelWatchLinkService({
    MethodChannel channel = const MethodChannel('app.submersion/watch_link'),
  }) : _channel = channel {
    _channel.setMethodCallHandler(_onCall);
  }

  final MethodChannel _channel;
  final _status = StreamController<WatchLinkStatus>.broadcast();
  final _inbox = StreamController<void>.broadcast();
  static final _log = LoggerService.forClass(MethodChannelWatchLinkService);

  @override
  Stream<WatchLinkStatus> get statusChanges => _status.stream;

  @override
  Stream<void> get inboxChanges => _inbox.stream;

  Future<Object?> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'onStatus':
        _status.add(_statusFrom(call.arguments));
      case 'onInbox':
        _inbox.add(null);
    }
    return null;
  }

  static WatchLinkStatus _statusFrom(Object? raw) {
    if (raw is! Map) return WatchLinkStatus.unsupported;
    return WatchLinkStatus(
      supported: raw['supported'] == true,
      paired: raw['paired'] == true,
      appInstalled: raw['appInstalled'] == true,
    );
  }

  /// A question to the native side, answered with [fallback] where there is
  /// no watch link (another platform, or an older native build).
  Future<T> _ask<T>(String method, T fallback, T Function(Object?) read) async {
    try {
      return read(await _channel.invokeMethod<Object?>(method));
    } on MissingPluginException {
      return fallback;
    } on PlatformException catch (e, stackTrace) {
      _log.error('Watch link $method failed', error: e, stackTrace: stackTrace);
      return fallback;
    }
  }

  @override
  Future<WatchLinkStatus> status() =>
      _ask('status', WatchLinkStatus.unsupported, _statusFrom);

  @override
  Future<void> pushState(WatchPhoneState state) =>
      _channel.invokeMethod<void>('pushState', state.toJsonString());

  @override
  Future<void> sendSites(WatchSiteCatalog catalog) =>
      _channel.invokeMethod<void>('sendSites', {
        'json': catalog.toJsonString(),
        'hash': catalog.hash,
      });

  @override
  Future<List<WatchMark>> pendingMarks() async {
    final raw = await _ask<List<Object?>>(
      'pendingMarks',
      const [],
      (value) => value is List ? value : const [],
    );
    final marks = <WatchMark>[];
    final unreadable = <String>[];
    for (final entry in raw) {
      final id = entry is Map ? entry['id'] : null;
      final json = entry is Map ? entry['json'] : null;
      final mark = json is String ? WatchMark.fromJsonString(json) : null;
      if (mark != null) {
        marks.add(mark);
      } else if (id is String) {
        unreadable.add(id);
      }
    }
    // A mark this build cannot read will never become readable: dropped,
    // so it does not come back on every launch.
    if (unreadable.isNotEmpty) {
      _log.warning('Dropped ${unreadable.length} unreadable watch mark(s)');
      await ackMarks(unreadable);
    }
    return marks;
  }

  @override
  Future<void> ackMarks(List<String> ids) async {
    if (ids.isEmpty) return;
    await _channel.invokeMethod<void>('ackMarks', ids);
  }

  @override
  Future<bool> takeSitesRequest() =>
      _ask('takeSitesRequest', false, (value) => value == true);

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _status.close();
    _inbox.close();
  }
}
