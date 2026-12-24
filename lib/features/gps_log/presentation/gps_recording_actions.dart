import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/gps_log/data/services/dive_mark_service.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/gps_log/presentation/widgets/surface_on_stop_dialog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

final _log = LoggerService.forClass(DiveMarkService);

/// How an attempt to start the surface GPS logger ended.
enum GpsStartOutcome {
  /// The recorder is running (or already was).
  started,

  /// The device's location service is switched off.
  locationOff,

  /// The app may not use the location, now or for good.
  permissionDenied,
}

/// Starts the surface GPS logger (discussion #289): the location service
/// check, the permission request, then the recorder. Shows nothing, so each
/// caller says what the outcome means in its own way: the Tracks card in a
/// snack bar, the Dive day page in a lasting notice (issue #6052).
Future<GpsStartOutcome> startGpsRecording(
  WidgetRef ref,
  AppLocalizations l10n,
) async {
  // Read before any await: the caller may rebuild or leave the tree while
  // the permission prompt is up.
  final recorder = ref.read(gpsTrackRecorderProvider);
  if (!await Geolocator.isLocationServiceEnabled()) {
    return GpsStartOutcome.locationOff;
  }
  var permission = await LocationService.instance.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await LocationService.instance.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    return GpsStartOutcome.permissionDenied;
  }
  await recorder.start(
    notificationTitle: l10n.gpsLogger_androidNotificationTitle,
    notificationText: l10n.gpsLogger_androidNotificationText,
  );
  return GpsStartOutcome.started;
}

/// "Entered water" with nothing recording (issue #637): the positions come
/// from the track, so the recording starts first. The draft is made either
/// way, since its time matters for no-fly even without a position. Returns
/// how the start went; a mark that fails is logged, never thrown, and
/// [onMarkFailed] is then called, for a caller with a way to tell the diver
/// that no dive was marked. A start that throws is thrown on, but only once
/// the dive has been marked.
Future<GpsStartOutcome> enterWaterStartingRecording(
  WidgetRef ref,
  AppLocalizations l10n,
  String diverId, {
  void Function()? onMarkFailed,
}) async {
  final marks = ref.read(diveMarkServiceProvider);
  try {
    return await startGpsRecording(ref, l10n);
  } finally {
    try {
      await marks.enteredWater(diverId: diverId);
    } catch (e, stackTrace) {
      // Nothing awaits a button's callback, so a failed write is logged here
      // rather than left unhandled.
      _log.error('Failed to mark a dive', error: e, stackTrace: stackTrace);
      onMarkFailed?.call();
    }
    // A caller that left the tree while the mark was being saved has no ref
    // left to ask with: using it would throw from here, in place of how the
    // start went. The dives table's tick re-reads the draft for whoever is
    // still watching.
    if (ref.context.mounted) ref.invalidate(markingDraftProvider);
  }
}

/// Stops the recording, first asking about a draft still open: the app
/// never invents an exit time on its own (issue #637). Cancelling the
/// question keeps recording.
Future<void> stopGpsRecording(BuildContext context, WidgetRef ref) async {
  final recorder = ref.read(gpsTrackRecorderProvider);
  final marks = ref.read(diveMarkServiceProvider);
  // Read from the repository, not a provider's future with no listener:
  // the dive open on this device, the one Surfaced would close.
  final open = await ref.read(diveDraftRepositoryProvider).openDraftFor(null);
  if (open != null) {
    if (!context.mounted) return;
    final surface = await showSurfaceOnStopDialog(
      context,
      entryTime: open.entryTime ?? open.dateTime,
    );
    if (surface == null) return;
    if (surface) {
      try {
        await marks.surfaced();
      } catch (e, stackTrace) {
        // The diver asked to stop: a failed Surfaced is logged and the
        // recording stops anyway, leaving the dive open for the prompt or
        // the detail page.
        _log.error(
          'Failed to mark a dive surfaced',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
  }
  await recorder.stop();
}
