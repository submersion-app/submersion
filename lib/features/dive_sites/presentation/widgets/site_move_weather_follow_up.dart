import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/site_weather_service.dart';
import 'package:submersion/features/weather/domain/services/site_move_weather.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('SiteMoveWeatherFollowUp');

/// How long the offer to fetch stays: long enough to read and decide.
const _offerDuration = Duration(seconds: 10);

/// What a saved site does for the weather of its dives when its coordinates
/// changed (issue #6273): offers to fetch it when the site gained
/// coordinates, and asks once whether to replace it when the site moved far.
///
/// Read what it needs before the save, since the page may be gone after it;
/// it shows on the app's navigator for the same reason.
class SiteMoveWeatherFollowUp {
  SiteMoveWeatherFollowUp.of(BuildContext context, WidgetRef ref)
    : _navigator = Navigator.of(context, rootNavigator: true),
      _messenger = ScaffoldMessenger.of(context),
      _service = ref.read(siteWeatherServiceProvider),
      _conditions = ref.read(bulkConditionsServiceProvider),
      // The distance the setting suggests sites within: a site moved further
      // than that is at another place (issue #6273).
      _farMeters = ref
          .read(settingsProvider)
          .siteMatchSensitivity
          .thresholds
          .outerRadiusMeters;

  final NavigatorState _navigator;
  final ScaffoldMessengerState _messenger;
  final SiteWeatherService _service;
  final BulkConditionsService _conditions;
  final double _farMeters;

  /// Follows the save of [after] from [before], for [diverId]'s dives. Never
  /// throws: the site is saved whatever comes of this.
  Future<void> run({
    required DiveSite before,
    required DiveSite after,
    String? diverId,
  }) async {
    try {
      final move = siteMoveWeather(
        before: before.location,
        after: after.location,
        farMeters: _farMeters,
      );
      if (move == SiteMoveWeather.none) return;
      final dives = await _service.divesAt(after.id, diverId: diverId);
      final gained = move == SiteMoveWeather.offerFetch;
      // At a site that had no coordinates, a dive's own GPS fix is where its
      // weather is from. One without a fix can hold fetched weather only from
      // an earlier position, such as one the diver removed.
      final affected = [
        for (final dive in dives)
          if (!gained || !dive.hasOwnFix) dive,
      ];
      await _replaceIfWanted(after, [
        for (final dive in affected)
          if (dive.isFetched) dive,
      ]);
      if (gained) {
        _offerFetch({
          for (final dive in affected)
            if (dive.hasGap && !dive.isFetched) dive.id,
        });
      }
    } catch (error, stackTrace) {
      _log.error(
        'The weather follow-up of site ${after.id} failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _replaceIfWanted(
    DiveSite site,
    List<SiteWeatherDive> fetched,
  ) async {
    final position = site.location;
    if (position == null || fetched.isEmpty || !_navigator.mounted) return;
    if (!await _askToReplace(site, fetched.length)) return;
    if (!_navigator.mounted) return;
    ConditionsRun replacing(List<SiteWeatherDive> dives) =>
        ({required onProgress, required isCancelled}) => _service.replace(
          site.id,
          dives,
          position: position,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
    await showConditionsRun(
      context: _navigator.context,
      total: fetched.length,
      run: replacing(fetched),
      // The question is asked at this save only, so what the run did not
      // reach is offered again here.
      retry: (ids) => replacing([
        for (final dive in fetched)
          if (ids.contains(dive.id)) dive,
      ]),
    );
  }

  void _offerFetch(Set<String> diveIds) {
    if (diveIds.isEmpty || !_messenger.mounted || !_navigator.mounted) return;
    final l10n = _navigator.context.l10n;
    _messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.importSummary_conditionsMissing(diveIds.length)),
        duration: _offerDuration,
        // An action defaults to persist: true (#406).
        persist: false,
        showCloseIcon: true,
        action: SnackBarAction(
          label: l10n.importSummary_fetchConditions,
          onPressed: () {
            if (!_navigator.mounted) return;
            // Tapping the action is the request, so no second confirm.
            showFetchConditionsFlow(
              context: _navigator.context,
              service: _conditions,
              diveIds: diveIds,
              confirm: false,
            );
          },
        ),
      ),
    );
  }

  /// Dismissing the question keeps the weather.
  Future<bool> _askToReplace(DiveSite site, int count) async {
    final replace = await showDialog<bool>(
      context: _navigator.context,
      builder: (context) {
        final l10n = context.l10n;
        return AlertDialog(
          constraints: const BoxConstraints(maxWidth: 480),
          title: Text(l10n.diveSites_moveWeather_title),
          content: Text(l10n.diveSites_moveWeather_body(count, site.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.diveLog_edit_siteWeatherReplace_keep),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.diveLog_edit_siteWeatherReplace_replace),
            ),
          ],
        );
      },
    );
    return replace ?? false;
  }
}
