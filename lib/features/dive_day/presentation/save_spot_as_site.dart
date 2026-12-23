import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/models/new_site_seed.dart';
import 'package:submersion/features/gps_log/data/services/gps_track_recorder.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('DiveDaySaveSpot');

/// How old the recorder's last real fix may be and still stand for where
/// the device is now (issue #6052). Past that a fresh fix is asked for: a
/// boat under way covers a lot of water in a minute.
const Duration kDiveDayFreshFix = Duration(seconds: 30);

/// Where the device is now: the recording's last real fix when it is at
/// most [kDiveDayFreshFix] old, otherwise [oneShot]. Null when neither has
/// a position; an older recorder fix is not used in its place.
Future<GeoPoint?> freshestFix(
  GpsTrackRecorder recorder, {
  required Future<GeoPoint?> Function() oneShot,
  DateTime Function()? now,
}) async {
  final last = recorder.lastRealFix;
  if (last != null) {
    final age = (now ?? () => DateTime.now().toUtc())().difference(last.at);
    if (age <= kDiveDayFreshFix) return last.position;
  }
  return oneShot();
}

/// A single position from the device, or null when there is none to be had
/// (location off, permission denied, no fix).
// no-tick: builds a function over the location service, not a query result.
final diveDayOneShotFixProvider = Provider<Future<GeoPoint?> Function()>(
  (ref) => () async {
    final here = await LocationService.instance.getCurrentLocation(
      includeGeocoding: false,
    );
    return here == null ? null : GeoPoint(here.latitude, here.longitude);
  },
);

/// Opens the new-site page with the current position filled in, or says
/// there is no position yet. The new site is linked to no dive here: the
/// app's own site matching proposes it.
Future<void> saveSpotAsSite(BuildContext context, WidgetRef ref) async {
  final noFix = context.l10n.diveDay_noFix;
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  GeoPoint? fix;
  try {
    fix = await freshestFix(
      ref.read(gpsTrackRecorderProvider),
      oneShot: ref.read(diveDayOneShotFixProvider),
    );
  } catch (e, stackTrace) {
    _log.error('Failed to get a position', error: e, stackTrace: stackTrace);
  }
  if (fix == null) {
    messenger.showSnackBar(SnackBar(content: Text(noFix)));
    return;
  }
  await router.push('/sites/new', extra: NewSiteSeed(location: fix));
}
