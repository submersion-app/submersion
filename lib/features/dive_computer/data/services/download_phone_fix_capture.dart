import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

const _log = LoggerService('DownloadPhoneFixCapture');

/// Opens the stream of phone positions, or returns null when there is none
/// to read (location off, permission refused).
typedef PhoneFixStreamOpener = Future<Stream<PhoneFix>?> Function();

/// Keeps the most accurate phone position seen while a dive computer
/// download runs (issue #5967). Started when the download wizard opens, so
/// the receiver has the whole connection and download to find a fix.
///
/// Reads a live stream only: a cached last known position carries no age a
/// caller could trust, so it is never used.
class DownloadPhoneFixCapture {
  DownloadPhoneFixCapture({
    PhoneFixStreamOpener? openStream,
    this.goodEnoughMeters = 10,
    this.maxDuration = const Duration(minutes: 10),
  }) : _openStream = openStream ?? (() => geolocatorPhoneFixes());

  final PhoneFixStreamOpener _openStream;

  /// A fix this accurate ends the capture: a better one changes nothing.
  final double goodEnoughMeters;

  /// The capture stops after this long, to spare the battery when the
  /// wizard is left open.
  final Duration maxDuration;

  StreamSubscription<PhoneFix>? _subscription;
  Timer? _timeout;
  bool _started = false;
  bool _stopped = false;
  PhoneFix? _best;

  /// The most accurate fix so far, or null when none arrived.
  PhoneFix? get bestFix => _best;

  /// Starts listening. Safe to call more than once; never throws.
  Future<void> start() async {
    if (_started || _stopped) return;
    _started = true;
    final Stream<PhoneFix>? stream;
    try {
      stream = await _openStream();
    } catch (e, stackTrace) {
      _log.warning(
        'Could not open the phone position stream',
        error: e,
        stackTrace: stackTrace,
      );
      return;
    }
    // Stopped while the permission prompt was open.
    if (stream == null || _stopped) return;
    _timeout = Timer(maxDuration, stop);
    _subscription = stream.listen(
      _offer,
      onError: (Object e, StackTrace stackTrace) {
        _log.warning(
          'Phone position stream failed',
          error: e,
          stackTrace: stackTrace,
        );
        stop();
      },
      cancelOnError: true,
    );
  }

  void _offer(PhoneFix fix) {
    final accuracy = fix.accuracyMeters;
    if (!accuracy.isFinite || accuracy < 0) return;
    final best = _best;
    if (best == null || accuracy <= best.accuracyMeters) _best = fix;
    if (accuracy <= goodEnoughMeters) stop();
  }

  /// Stops listening and keeps the best fix. Safe to call more than once.
  Future<void> stop() async {
    _stopped = true;
    _timeout?.cancel();
    _timeout = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }
}

/// [position] as a [PhoneFix], its time in the wall-clock-UTC form dive
/// times are stored in.
PhoneFix phoneFixFromPosition(Position position) => PhoneFix(
  point: GeoPoint(position.latitude, position.longitude),
  accuracyMeters: position.accuracy,
  takenAtWallClock: asWallClockUtc(position.timestamp.toLocal()),
);

/// The device's live positions. Null when location is off or the
/// permission not granted.
///
/// Asks for the permission only when [mayAsk] says so, and then calls
/// [onAsked]: the wizard asks once per device, so a diver who declined is
/// not met by the prompt at every download (Android keeps reporting a
/// declined permission as askable).
Future<Stream<PhoneFix>?> geolocatorPhoneFixes({
  bool mayAsk = false,
  void Function()? onAsked,
}) async {
  if (!await Geolocator.isLocationServiceEnabled()) return null;
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied && mayAsk) {
    onAsked?.call();
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever ||
      permission == LocationPermission.unableToDetermine) {
    return null;
  }
  return Geolocator.getPositionStream(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  ).map(phoneFixFromPosition);
}
