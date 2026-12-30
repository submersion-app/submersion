import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_applier.dart';
import 'package:submersion/features/watch_companion/data/services/watch_site_catalog_builder.dart';
import 'package:submersion/features/watch_companion/data/services/watch_state_builder.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_phone_state.dart';

/// Keeps the watch in step with the logbook (issue #637): pushes the bound
/// diver's state and sites, and turns the watch's marks into dives.
///
/// The watch belongs to one diver, the one who turned the link on. While no
/// diver is bound, or the bound one no longer exists, nothing of any diver
/// is pushed and the watch's marks stay where they are: they are never
/// filed under whoever happens to be active. A mark names the diver the
/// watch belonged to when its dive began, and is filed under that diver,
/// whoever the link belongs to by the time the mark arrives.
class WatchLinkCoordinator {
  WatchLinkCoordinator({
    required WatchLinkService link,
    required WatchStateBuilder states,
    required WatchSiteCatalogBuilder catalogs,
    required WatchMarkApplier applier,
    required SharedPreferences prefs,
    required String? Function() boundDiverId,
    required Future<bool> Function(String diverId) diverExists,
    DateTime Function()? now,
  }) : _link = link,
       _states = states,
       _catalogs = catalogs,
       _applier = applier,
       _prefs = prefs,
       _boundDiverId = boundDiverId,
       _diverExists = diverExists,
       _now = now ?? DateTime.now {
    final pushed = prefs.getInt(lastPushKey);
    lastPushed.value = pushed == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(pushed);
  }

  final WatchLinkService _link;
  final WatchStateBuilder _states;
  final WatchSiteCatalogBuilder _catalogs;
  final WatchMarkApplier _applier;
  final SharedPreferences _prefs;
  final String? Function() _boundDiverId;
  final Future<bool> Function(String diverId) _diverExists;
  final DateTime Function() _now;

  static final _log = LoggerService.forClass(WatchLinkCoordinator);

  /// The hash of the site list last sent, so an unchanged list goes once.
  static const sitesHashKey = 'watch_link_sites_hash';

  /// Whether the last state pushed said the link is on.
  static const pushedEnabledKey = 'watch_link_pushed_enabled';
  static const lastPushKey = 'watch_link_last_push_ms';

  /// When the watch was last sent a diver's state, for the settings page.
  final ValueNotifier<DateTime?> lastPushed = ValueNotifier(null);

  /// The work in hand: pushes and mark intake run one at a time.
  Future<void> _tail = Future.value();

  Future<void> _inTurn(Future<void> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.catchError((Object _) {});
    return result;
  }

  /// A push, and a run of marks, that have been asked for and not begun.
  /// One that has not begun reads the logbook as it will be when its turn
  /// comes, so it also serves whoever asks until then: a burst of changes
  /// (an import writes one site at a time) builds the site list once, not
  /// once per change. One that has begun may already have read, so a later
  /// request waits its own turn.
  Future<void>? _waitingPush;
  Future<void>? _waitingDrain;

  Future<String?> _diver() async {
    final diverId = _boundDiverId();
    if (diverId == null || !await _diverExists(diverId)) return null;
    return diverId;
  }

  /// Sends the watch the bound diver's state, and the site list when it
  /// changed or the watch asked for it. Never throws.
  Future<void> push() => _waitingPush ??= _inTurn(() async {
    _waitingPush = null;
    try {
      final status = await _link.status();
      // Nothing to send to: no watch, or the app is not on it yet.
      if (!status.supported || !status.paired || !status.appInstalled) {
        return;
      }
      final diverId = await _diver();
      if (diverId == null) {
        await _pushDisabled();
        return;
      }
      final catalog = await _catalogs.build(diverId: diverId);
      final asked = await _link.takeSitesRequest();
      if (asked || _prefs.getString(sitesHashKey) != catalog.hash) {
        try {
          await _link.sendSites(catalog);
        } catch (_) {
          // The watch's request is already taken, so the list must not
          // count as sent: with no hash kept, the next push sends it.
          await _prefs.remove(sitesHashKey);
          rethrow;
        }
        await _prefs.setString(sitesHashKey, catalog.hash);
      }
      final now = _now();
      await _link.pushState(
        await _states.build(
          diverId: diverId,
          now: now.toUtc(),
          sitesHash: catalog.hash,
        ),
      );
      await _prefs.setBool(pushedEnabledKey, true);
      await _prefs.setInt(lastPushKey, now.millisecondsSinceEpoch);
      lastPushed.value = now;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update the watch',
        error: e,
        stackTrace: stackTrace,
      );
    }
  });

  /// Tells the watch once that the link is off, so it stops showing a
  /// diver's values. The site list is forgotten, to be sent again when the
  /// link comes back, perhaps for another diver.
  Future<void> _pushDisabled() async {
    if (_prefs.getBool(pushedEnabledKey) == false) return;
    await _link.pushState(WatchPhoneState.disabled(now: _now().toUtc()));
    await _prefs.setBool(pushedEnabledKey, false);
    await _prefs.remove(sitesHashKey);
  }

  /// Applies the marks the watch sent, oldest first, and acknowledges the
  /// ones applied. A mark that fails stops the run, so a later one is never
  /// applied ahead of it; both stay for the next run. Never throws.
  ///
  /// A mark goes to the diver it names, not to the bound one: the watch may
  /// have been handed on before its marks arrived, and a dive belongs in
  /// the logbook of whoever dived it. One whose diver is no longer on this
  /// phone is dropped. A mark that names no diver (the watch had been told
  /// of none) goes to the bound diver, as every mark once did.
  Future<void> drainMarks() => _waitingDrain ??= _inTurn(() async {
    _waitingDrain = null;
    try {
      final bound = await _diver();
      if (bound == null) return;
      final applied = <String>[];
      try {
        for (final mark in await _link.pendingMarks()) {
          final named = mark.diverId;
          if (named != null && named != bound && !await _diverExists(named)) {
            _log.warning('Dropped a watch mark for a diver who is gone');
          } else {
            await _applier.apply(mark, diverId: named ?? bound);
          }
          applied.add(mark.id);
        }
      } finally {
        await _link.ackMarks(applied);
      }
    } catch (e, stackTrace) {
      _log.error(
        'Failed to apply marks from the watch',
        error: e,
        stackTrace: stackTrace,
      );
    }
  });

  void dispose() => lastPushed.dispose();
}
