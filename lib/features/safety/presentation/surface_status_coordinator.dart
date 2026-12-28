import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/safety/data/services/live_activity_store.dart';
import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/safety/presentation/providers/surface_status_providers.dart';
import 'package:submersion/features/safety/presentation/surface_status_payload.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Keeps the iOS widget and Live Activity in step with [surfaceStatusProvider]
/// while the app runs (issue #5255).
///
/// One pass at a time: a change during a pass asks for one more after it, so
/// a sync that writes ten dives cannot start two activities, and the last
/// state always wins.
class SurfaceStatusCoordinator {
  SurfaceStatusCoordinator({
    required ProviderContainer container,
    required Locale Function() locale,
    required bool Function() isResumed,
  }) : _container = container,
       _locale = locale,
       _isResumed = isResumed;

  static final _log = LoggerService.forClass(SurfaceStatusCoordinator);

  final ProviderContainer _container;

  /// The language the app is shown in.
  final Locale Function() _locale;

  /// Whether the app is in front: iOS starts an activity only then.
  final bool Function() _isResumed;

  final _subscriptions = <ProviderSubscription<Object?>>[];
  Future<void>? _running;
  bool _again = false;
  bool _disposed = false;

  /// What the widget and the activity last took, so neither is sent the same
  /// content twice.
  String? _published;
  String? _shown;

  void start() {
    void changed(Object? _, Object? _) => unawaited(_request());
    _subscriptions.addAll([
      _container.listen(surfaceStatusProvider, changed),
      _container.listen(localeProvider, changed),
      _container.listen(timeFormatProvider, changed),
      _container.listen(liveActivityEnabledProvider, changed),
    ]);
    unawaited(_request());
  }

  /// Reads the dives again, for what changes without a write to them: the
  /// time, the phone's time zone and language, and what the diver did with
  /// the activity. The no-fly page follows, so that both read the dives in
  /// the same zone.
  Future<void> check() {
    if (_disposed) return Future<void>.value();
    _container
      ..invalidate(surfaceStatusProvider)
      ..invalidate(noFlyStatusProvider)
      ..invalidate(liveActivitySupportProvider);
    return _request();
  }

  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _subscriptions.clear();
  }

  Future<void> _request() {
    if (_disposed) return Future<void>.value();
    _again = true;
    return _running ??= _drain();
  }

  Future<void> _drain() async {
    // Leaves the caller first: [_running] must be set before it is cleared.
    await null;
    while (_again && !_disposed) {
      _again = false;
      try {
        await _pass();
      } catch (e, stackTrace) {
        _log.warning(
          'Could not show the surface status outside the app',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
    _running = null;
  }

  Future<void> _pass() async {
    // The sample logbook's dives are not the diver's: what the widget and the
    // activity show stays until the diver's own logbook is back.
    if (DemoModeGate.instance.isActive) return;

    // Switched off, it goes whatever the dives say: they may be unreadable.
    final bridge = _container.read(surfaceStatusBridgeProvider);
    if (!_container.read(liveActivityStoreProvider).enabled) {
      await _endActivity(bridge);
      if (_disposed) return;
    }

    // The value now, never its future: a query that keeps failing would hold
    // up every later pass. The listener brings the next value here.
    final current = _container.read(surfaceStatusProvider);
    final status = current.value;
    if (status == null || current.isLoading || current.hasError) return;

    final locale = _locale();
    final payload = surfaceStatusPayload(
      status,
      l10n: lookupAppLocalizations(locale),
      language: locale.languageCode,
      use24Hour:
          _container.read(timeFormatProvider) == TimeFormat.twentyFourHour,
    );
    if (payload != _published && await bridge.publish(payload)) {
      _published = payload;
    }
    if (_disposed) return;
    await _updateActivity(bridge, status, payload);
  }

  Future<void> _endActivity(SurfaceStatusBridge bridge) async {
    if (await bridge.presence() == LiveActivityPresence.none) return;
    await bridge.end();
    _shown = null;
  }

  Future<void> _updateActivity(
    SurfaceStatusBridge bridge,
    SurfaceStatus status,
    String payload,
  ) async {
    final presence = await bridge.presence();
    final allowed =
        presence == LiveActivityPresence.active ||
        await bridge.support() == LiveActivitySupport.on;
    if (_disposed) return;

    final LiveActivityStore store = _container.read(liveActivityStoreProvider);
    final enabled = store.enabled;
    final (:action, :memory) = decideLiveActivity(
      enabled: enabled,
      allowed: allowed,
      status: status,
      presence: presence,
      memory: store.memory,
      now: clock.now().toUtc(),
    );
    final staleAt = status.noFly?.until;
    switch (action) {
      case LiveActivityAction.nothing:
        break;
      case LiveActivityAction.start:
        if (!_isResumed() ||
            !allowed ||
            !await bridge.start(payload, staleAt: staleAt)) {
          return;
        }
        _shown = payload;
      case LiveActivityAction.update:
        if (payload != _shown) {
          await bridge.update(payload, staleAt: staleAt);
          _shown = payload;
        }
      case LiveActivityAction.end:
        await bridge.end();
        _shown = null;
    }
    // The switch moved meanwhile, which starts a fresh record; the pass it
    // asked for decides again.
    if (store.enabled == enabled && memory != store.memory) {
      await store.saveMemory(memory);
    }
  }
}
