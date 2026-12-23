import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_coordinator.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_applier.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_ledger.dart';
import 'package:submersion/features/watch_companion/data/services/watch_site_catalog_builder.dart';
import 'package:submersion/features/watch_companion/data/services/watch_state_builder.dart';

/// Which diver the Apple Watch link belongs to on this device (issue #637).
/// Null means off.
///
/// A watch is one person's, while the app can hold several divers. The link
/// is bound to the diver who turned it on: the watch shows that diver's
/// surface interval, no-fly time, units and sites, and its marks go to that
/// diver's dives, whoever is active. Kept in SharedPreferences, as the Apple
/// Health switches are: it describes the watch paired to this phone.
class WatchLinkSettingsNotifier extends StateNotifier<String?> {
  WatchLinkSettingsNotifier(
    this._prefs, {
    required Future<bool> Function(String diverId) diverExists,
  }) : _diverExists = diverExists,
       super(_prefs.getString(prefsKey));

  final SharedPreferences _prefs;
  final Future<bool> Function(String diverId) _diverExists;

  static const prefsKey = 'watch_link_diver';
  static final _log = LoggerService.forClass(WatchLinkSettingsNotifier);

  /// The last write queued: each waits for the one before, so what is saved
  /// follows the order the changes were made in.
  Future<void> _writes = Future<void>.value();

  Future<void> enable(String diverId) => _set(diverId);

  Future<void> disable() => _set(null);

  /// Turns the link off when its diver no longer exists (deleted, or merged
  /// into another profile), so nothing of anyone else's reaches the watch.
  /// The lookup awaits the database, so the state is read again after it: a
  /// change made meanwhile is kept.
  ///
  /// Never throws: it is started without being awaited, and a lookup that
  /// fails leaves the link as it is for the next check.
  Future<void> verifyBoundDiver() async {
    final before = state;
    if (before == null) return;
    try {
      if (await _diverExists(before)) return;
      if (state == before) await _set(null);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to check the diver the watch belongs to',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _set(String? diverId) {
    state = diverId;
    final write = _writes.then((_) async {
      if (diverId == null) {
        await _prefs.remove(prefsKey);
      } else {
        await _prefs.setString(prefsKey, diverId);
      }
    });
    _writes = write.catchError((Object _) {});
    return write;
  }
}

// no-tick: the value is a device preference, not a query result. The diver
// lookup only checks that the bound diver still exists, on demand.
final watchLinkSettingsProvider =
    StateNotifierProvider<WatchLinkSettingsNotifier, String?>((ref) {
      final notifier = WatchLinkSettingsNotifier(
        ref.watch(sharedPreferencesProvider),
        diverExists: (id) async =>
            await ref.read(diverRepositoryProvider).getDiverById(id) != null,
      );
      notifier.verifyBoundDiver();
      return notifier;
    });

/// The link to the watch app: iOS only. Null elsewhere.
// no-tick: builds the link SERVICE, not a query result.
final watchLinkServiceProvider = Provider<WatchLinkService?>((ref) {
  if (!HostPlatform.isIOS) return null;
  final service = MethodChannelWatchLinkService();
  ref.onDispose(service.dispose);
  return service;
});

/// Whether a watch is paired and has the app, following the system as it
/// changes. Unsupported off iOS.
// no-tick: follows the paired watch, not the database.
final watchLinkStatusProvider = StreamProvider<WatchLinkStatus>((ref) async* {
  final link = ref.watch(watchLinkServiceProvider);
  if (link == null) {
    yield WatchLinkStatus.unsupported;
    return;
  }
  yield await link.status();
  yield* link.statusChanges;
});

/// Pushes to the watch and applies its marks. Null off iOS.
// no-tick: builds the coordinator SERVICE, not a query result.
final watchLinkCoordinatorProvider = Provider<WatchLinkCoordinator?>((ref) {
  final link = ref.watch(watchLinkServiceProvider);
  if (link == null) return null;
  final dives = ref.watch(diveRepositoryProvider);
  final drafts = ref.watch(diveDraftRepositoryProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  final coordinator = WatchLinkCoordinator(
    link: link,
    states: WatchStateBuilder(
      dives: dives,
      drafts: drafts,
      // The bound diver's own settings, who need not be the active one.
      settingsFor: (diverId) async =>
          await ref
              .read(diverSettingsRepositoryProvider)
              .getSettingsForDiver(diverId) ??
          const AppSettings(),
      diverName: (diverId) async =>
          (await ref.read(diverRepositoryProvider).getDiverById(diverId))?.name,
    ),
    catalogs: WatchSiteCatalogBuilder(
      sites: ref.watch(siteRepositoryProvider),
      features: ref.watch(siteFeatureRepositoryProvider),
    ),
    applier: WatchMarkApplier(
      drafts: drafts,
      dives: dives,
      ledger: WatchMarkLedger(prefs),
      marks: ref.watch(diveMarkServiceProvider),
    ),
    prefs: prefs,
    boundDiverId: () => ref.read(watchLinkSettingsProvider),
    diverExists: (id) async =>
        await ref.read(diverRepositoryProvider).getDiverById(id) != null,
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// When the watch was last sent a diver's state, for the settings page.
/// Null off iOS.
// no-tick: a listenable the coordinator owns, not a query result.
final watchLinkLastPushedProvider = Provider<ValueListenable<DateTime?>?>(
  (ref) => ref.watch(watchLinkCoordinatorProvider)?.lastPushed,
);

/// Keeps the watch in step (issue #637): re-run on every change to dives,
/// sites or their map points, here or from another device, and on the
/// link's switch and the settings the watch shows. Listened to for the
/// app's lifetime; never fails.
final watchLinkSyncProvider = FutureProvider<void>((ref) async {
  final coordinator = ref.watch(watchLinkCoordinatorProvider);
  if (coordinator == null) return;
  ref.invalidateSelfWhen(ref.watch(diveRepositoryProvider).watchDivesChanges());
  ref.invalidateSelfWhen(ref.watch(siteRepositoryProvider).watchSitesChanges());
  ref.invalidateSelfWhen(
    ref.watch(siteFeatureRepositoryProvider).watchFeatureChanges(),
  );
  ref.watch(watchLinkSettingsProvider);
  // A tick only: the values sent are the bound diver's, read from the
  // repository, and they change while that diver is the active one.
  ref.watch(
    settingsProvider.select(
      (s) => (s.distanceUnit, s.timeFormat, s.noFlyPreset),
    ),
  );
  ref.watch(watchLinkStatusProvider);
  await coordinator.push();
});

/// Starts the watch link for the app's lifetime: the watch follows the
/// logbook, and its marks become dives as they arrive. Returns what to call
/// on dispose. Does nothing off iOS.
void Function() startWatchLink(WidgetRef ref) {
  final link = ref.read(watchLinkServiceProvider);
  final coordinator = ref.read(watchLinkCoordinatorProvider);
  if (link == null || coordinator == null) return () {};

  ref.listenManual<AsyncValue<void>>(
    watchLinkSyncProvider,
    (_, _) {},
    fireImmediately: true,
  );

  // A mark, or the watch asking for the site list: the push answers both,
  // since new dives also re-run the sync on their own.
  Future<void> inbox() async {
    await coordinator.drainMarks();
    await coordinator.push();
  }

  final arrivals = link.inboxChanges.listen((_) => unawaited(inbox()));
  // Marks that waited while the link was off belong to the diver it is
  // turned on for; the sync's own push follows the new drafts.
  ref.listenManual<String?>(watchLinkSettingsProvider, (_, diverId) {
    if (diverId != null) unawaited(coordinator.drainMarks());
  });
  // A restored or moved database is another logbook.
  final reopened = DatabaseService.instance.generationChanges.listen(
    (_) => ref.invalidate(watchLinkSyncProvider),
  );
  // Marks that arrived while the app was closed.
  unawaited(coordinator.drainMarks());

  return () {
    unawaited(arrivals.cancel());
    unawaited(reopened.cancel());
  };
}
