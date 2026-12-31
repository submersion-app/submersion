import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_day/domain/dive_day_step.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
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

/// How long a live position is waited for before there is none.
const Duration kDiveDayOneShotTimeout = Duration(seconds: 15);

/// A single live position from the device, or null when there is none to be
/// had (location off, permission denied, no fix in time, or only one too
/// coarse for the recorder to keep).
///
/// Asked of the platform directly rather than through `LocationService`:
/// that falls back to the device's last known position, which can be hours
/// old and miles away, and the site would be saved there.
// no-tick: builds a function over the platform's location, not a query
// result.
final diveDayOneShotFixProvider = Provider<Future<GeoPoint?> Function()>(
  (ref) => () async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      final here = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: kDiveDayOneShotTimeout,
        ),
      );
      // A fix the recorder itself refuses (approximate location only, the
      // first coarse fix under cover) is no position: the site would be
      // saved hundreds of metres off, and matched to dives from there.
      if (here.accuracy > GpsTrackRecorder.maxAccuracyMeters) return null;
      return GeoPoint(here.latitude, here.longitude);
    } catch (e) {
      // No fix in time, or the platform refused: there is no position.
      _log.warning('No live position for Save this spot: $e');
      return null;
    }
  },
);

/// Opens the new-site page with the current position filled in, or says
/// there is no position yet. The new site is linked to no dive here: the
/// app's own site matching proposes it.
Future<void> saveSpotAsSite(BuildContext context, WidgetRef ref) async {
  final noFix = context.l10n.diveDay_noFix;
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  // The page's own route, to tell afterwards whether it is still the one in
  // front.
  final route = ModalRoute.of(context);
  GeoPoint? fix;
  try {
    fix = await freshestFix(
      ref.read(gpsTrackRecorderProvider),
      oneShot: ref.read(diveDayOneShotFixProvider),
    );
  } catch (e, stackTrace) {
    _log.error('Failed to get a position', error: e, stackTrace: stackTrace);
  }
  // A fix can take half a minute. A diver who has left the page by then,
  // opened a dive over it, or gone in, did not ask for a form or a message
  // over what they see now.
  if (!context.mounted) return;
  if (route != null && !route.isCurrent) return;
  if (ref.read(diveDayStepProvider) != DiveDayStep.betweenDives) return;
  if (fix == null) {
    messenger.showSnackBar(SnackBar(content: Text(noFix)));
    return;
  }
  await router.push('/sites/new', extra: NewSiteSeed(location: fix));
}
