import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/presentation/providers/app_lock_provider.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/agent_access/data/agent_access_preferences.dart';
import 'package:submersion/features/agent_access/data/agent_access_token_store.dart';
import 'package:submersion/features/agent_access/data/agent_tool_gate.dart';
import 'package:submersion/features/agent_access/data/diver_context.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/server/agent_access_server.dart';
import 'package:submersion/features/agent_access/data/sql/sql_window_runner.dart';
import 'package:submersion/features/agent_access/data/tools/agent_tool_registry.dart';
import 'package:submersion/features/agent_access/data/writes/agent_write_services.dart';
import 'package:submersion/features/agent_access/domain/agent_access_settings.dart';
import 'package:submersion/features/agent_access/presentation/providers/agent_write_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/documents/presentation/providers/document_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_providers.dart';
import 'package:submersion/features/notifications/presentation/providers/notification_providers.dart';
import 'package:submersion/features/planner/data/services/stored_series_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_follow_providers.dart';
import 'package:submersion/features/query/presentation/providers/query_cache_awaits.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final agentAccessPreferencesProvider = Provider<AgentAccessPreferences>(
  (ref) => AgentAccessPreferences(ref.watch(sharedPreferencesProvider)),
);

/// Whether agent access exists on this device at all: on the desktop. The
/// Data tools row and the server lifecycle both read this.
final agentAccessAvailableProvider = Provider<bool>(
  (ref) => ref.watch(deviceCapabilitiesProvider).agentAccess,
);

/// The per-device agent access settings, persisted on every change.
final agentAccessSettingsProvider =
    NotifierProvider<AgentAccessSettingsNotifier, AgentAccessSettings>(
      AgentAccessSettingsNotifier.new,
    );

class AgentAccessSettingsNotifier extends Notifier<AgentAccessSettings> {
  @override
  AgentAccessSettings build() =>
      ref.watch(agentAccessPreferencesProvider).read();

  Future<void> setEnabled(bool enabled) =>
      _update(state.copyWith(enabled: enabled));

  Future<void> setPort(int port) => _update(state.copyWith(port: port));

  Future<void> setConfirmWrites(bool confirm) =>
      _update(state.copyWith(confirmWrites: confirm));

  /// Writes are chained so a burst of changes reaches disk in the order the
  /// state took them; the last write always carries the newest snapshot.
  Future<void> _writes = Future.value();

  Future<void> _update(AgentAccessSettings next) {
    state = next;
    final prefs = ref.read(agentAccessPreferencesProvider);
    final write = _writes.then((_) => prefs.write(next));
    _writes = write.then((_) {}, onError: (_) {});
    return write;
  }
}

final agentAccessTokenStoreProvider = Provider<AgentAccessTokenStore>(
  (ref) => AgentAccessTokenStore(),
);

/// The stored token, or null until the server has been enabled once. Only
/// the controller creates tokens; the settings page watches this and the
/// controller invalidates it after an ensure or a rotation.
final agentAccessTokenProvider = FutureProvider<String?>(
  (ref) => ref.watch(agentAccessTokenStoreProvider).read(),
);

/// The listener's status, for the settings page.
final agentAccessStatusProvider = StreamProvider<AgentAccessStatus>((ref) {
  // Subscribe before emitting the current value, so a status published in
  // between is never lost (an async* generator subscribes only after its
  // first yield is consumed).
  final server = AgentAccessServer.instance;
  final out = StreamController<AgentAccessStatus>();
  final sub = server.statusStream.listen(out.add);
  out.add(server.status);
  ref.onDispose(() {
    unawaited(sub.cancel());
    unawaited(out.close());
  });
  return out.stream;
});

// no-tick: a long-lived service controller; it reads no table itself and
// the tools it builds resolve the database per request.
/// Keeps the MCP listener in step with the settings: on while enabled on a
/// desktop platform, off otherwise, restarted when the port changes.
///
/// Read once from the app root so it lives with the `ProviderScope`; its
/// dispose stops the server, and the process-wide [AgentAccessServer]
/// makes the next scope's start wait for that stop.
final agentAccessControllerProvider = Provider<AgentAccessController>((ref) {
  final controller = AgentAccessController(ref);
  ref.listen<AgentAccessSettings>(
    agentAccessSettingsProvider,
    (_, _) => unawaited(controller.sync()),
  );
  ref.listen<bool>(
    agentAccessAvailableProvider,
    (_, _) => unawaited(controller.sync()),
  );
  unawaited(controller.sync());
  ref.onDispose(() {
    controller.dispose();
    unawaited(AgentAccessServer.instance.stop());
  });
  return controller;
});

class AgentAccessController {
  AgentAccessController(this._ref);

  static const _log = LoggerService('AgentAccess');

  final Ref _ref;
  Future<void> _queue = Future.value();
  String? _token;
  bool _disposed = false;

  /// Process-wide, like [AgentAccessServer.instance], and unlike the server
  /// built per request below: a statement that cannot be stopped outlives a
  /// scope rebuild too, so its busy flag must. Reads the file at call time, so
  /// a restore, a storage move or an encryption change is seen by the next
  /// statement.
  static final _sqlRunner = SqlWindowRunner(file: liveSqlDatabaseFile);

  /// Re-arms an item's service reminders after an agent changes its clocks
  /// or history, as the service record notifier does: only while reminders
  /// are on, and a failure is logged, never the write's.
  Future<void> _refreshGearReminders(String equipmentId) async {
    try {
      final settings = _ref.read(settingsProvider);
      if (!settings.notificationsEnabled) return;
      final item = await _ref
          .read(equipmentRepositoryProvider)
          .getEquipmentById(equipmentId);
      if (item == null) return;
      await _ref
          .read(notificationSchedulerProvider)
          .updateForEquipment(item: item, globalSettings: settings);
    } catch (e, stackTrace) {
      _log.warning(
        'Failed to reschedule reminders after an agent service write',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Called when the owning provider is disposed (a scope rebuild). A sync
  /// still awaiting the keychain, the settings or the package info resumes
  /// afterwards, sees this, and stops short of starting a listener the old
  /// scope would own or reading through a disposed Ref.
  void dispose() => _disposed = true;

  /// Brings the server in line with the current settings. Calls are
  /// serialised so a burst of settings changes never interleaves starts
  /// and stops.
  Future<void> sync() {
    final next = _queue.then((_) => _guardedSync());
    _queue = next;
    return next;
  }

  /// A failure anywhere in [_syncOnce] (the keychain refusing the token, a
  /// bind error the server did not classify) must reach the settings page
  /// and the log; the diver's one action on this feature never fails quietly.
  Future<void> _guardedSync() async {
    try {
      await _syncOnce();
    } catch (e, stackTrace) {
      _log.error(
        'Agent access could not start',
        error: e,
        stackTrace: stackTrace,
      );
      AgentAccessServer.instance.publishError(
        'Could not start agent access: $e',
      );
    }
  }

  /// The token the running server accepts, for tests.
  @visibleForTesting
  String? get currentToken => _token;

  /// Rotates the bearer token. Running sessions see the new token on their
  /// next request because the server reads it through [_token]. The
  /// rotation takes its turn in the same queue as [sync], so a start that
  /// is still reading the old token can never assign it back afterwards.
  Future<String> regenerateToken() {
    final next = _queue.then((_) async {
      final token = await _ref.read(agentAccessTokenStoreProvider).regenerate();
      _token = token;
      if (!_disposed) _ref.invalidate(agentAccessTokenProvider);
      return token;
    });
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _syncOnce() async {
    if (_disposed) return;
    final settings = _ref.read(agentAccessSettingsProvider);
    final server = AgentAccessServer.instance;
    if (!settings.enabled || !_ref.read(agentAccessAvailableProvider)) {
      await server.stop();
      return;
    }
    // Tools read diver unit preferences; before the first load those are
    // placeholders.
    await awaitCurrentDiverSettings(_ref);
    if (_disposed) return;
    final String token;
    try {
      token = await _ref.read(agentAccessTokenStoreProvider).ensure();
    } catch (e) {
      throw StateError('Could not read the access token: $e');
    }
    if (_disposed) return;
    final hadToken = _token != null;
    _token = token;
    if (!hadToken) _ref.invalidate(agentAccessTokenProvider);
    final status = server.status;
    if (status.listening && status.port == settings.port) return;
    final appVersion = await _appVersion();
    if (_disposed) return;
    await server.start(
      port: settings.port,
      token: () => _token ?? '',
      serverSpec: () => _buildServer(appVersion),
    );
  }

  Future<String> _appVersion() async {
    try {
      return (await _ref.read(packageInfoProvider.future)).version;
    } catch (_) {
      return 'unknown';
    }
  }

  /// Runs once per MCP session (or per request on the stateless protocol),
  /// so everything here is cheap and nothing touches the database until a
  /// tool runs.
  AgentServerSpec _buildServer(String appVersion) {
    final divers = _ref.read(diverRepositoryProvider);
    final settings = _ref.read(diverSettingsRepositoryProvider);
    // One answer to who is active, for reads and writes alike.
    Future<String?> activeDiverId() =>
        _ref.read(validatedCurrentDiverIdProvider.future);
    final loader = DiverContextLoader(
      db: () => DatabaseService.instance.database,
      divers: divers,
      settings: settings,
      localeTag: _ref.read(localeProvider),
      activeDiverId: activeDiverId,
    );
    final records = RecordRepositories(activeDiverId: activeDiverId);
    // The app's language as it is when a tool runs, for every tool's text.
    AppLocalizations strings() => l10nForLocaleTag(_ref.read(localeProvider));
    // Read as the planner reads it, so a plan an agent computes or saves
    // after a logged dive carries in exactly what the planner's would. An
    // agent names the dive by id, so a planned entry is refused as no
    // logged dive rather than followed as if it had been dived.
    final followOf = loggedDivesOnly(
      (diveId) =>
          _ref.container.awaitFuture(seriesFollowProvider(diveId).future),
      _ref.read(diveRepositoryProvider),
    );
    return AgentServerSpec(
      registry: AgentToolRegistry.standard(
        loader: loader,
        divers: divers,
        settings: settings,
        records: records,
        sql: _sqlRunner,
        followOf: followOf,
        planCaveat: () => strings().planning_disclaimer_dialog_body,
        // `deco` answers from the app's analysis where the computer recorded
        // no deco data (#4461), so a query waits for those verdicts as the
        // dive list does.
        prepareQueryCaches: (diverId, tables) =>
            prepareQueryCachesFor(_ref, diverId, tables),
        // The app's own conditions fetch, on its weather client.
        conditions: _ref.read(bulkConditionsServiceProvider),
        writes: AgentWriteServices(
          records: records,
          plans: _ref.read(agentWritePlanStoreProvider),
          confirmer: _ref.read(agentWriteConfirmerProvider),
          confirmEnabled: () =>
              _ref.read(agentAccessSettingsProvider).confirmWrites,
          rearmDocuments: _ref.read(documentMutationsProvider).rearmReminders,
          refreshGearReminders: _refreshGearReminders,
          strings: strings,
          followOf: followOf,
          // Read when a cover is chosen, not when the server is built.
          queueCoverUpload: (mediaId) => _ref
              .read(speciesCoverAdopterProvider)
              .queueIfNewlyEligible(mediaId),
        ),
      ),
      gate: AgentToolGate(isLocked: () => _ref.read(appLockNotifierProvider)),
      appVersion: appVersion,
    );
  }
}
