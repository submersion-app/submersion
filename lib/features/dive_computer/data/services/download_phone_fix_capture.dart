import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

const _log = LoggerService('DownloadPhoneFixCapture');

/// Opens the stream of phone positions, or returns null when there is none
/// to read (location off, permission refused).
typedef PhoneFixStreamOpener = Future<Stream<PhoneFix>?> Function();

/// How old a position may be when it arrives and still count as live. iOS
/// starts a stream with the last position it knew, which can be from
/// another place hours ago. Not zero, so a phone clock running a little
/// ahead of the receiver's time does not turn every fix away.
const Duration kPhoneFixMaxAge = Duration(seconds: 30);

/// How long a one-time position is waited for (see [geolocatorPhoneFixes]).
const Duration _currentPositionTimeout = Duration(seconds: 30);

/// Keeps the most accurate phone position seen while a dive computer
/// download runs (issue #5967). Started with the download, so the receiver
/// has the whole connection and transfer to find a fix. Once the download
/// has ended the diver may walk or sail off, so a usable position is no
/// longer replaced ([settleFor]).
///
/// Counts live positions only: one older than [kPhoneFixMaxAge] as it
/// arrives is passed over, however accurate it is.
class DownloadPhoneFixCapture {
  DownloadPhoneFixCapture({
    PhoneFixStreamOpener? openStream,
    this.goodEnoughMeters = 10,
    this.maxDuration = const Duration(minutes: 10),
    DateTime Function()? wallClockNow,
  }) : _openStream = openStream ?? (() => geolocatorPhoneFixes()),
       _wallClockNow = wallClockNow ?? (() => asWallClockUtc(clock.now()));

  final PhoneFixStreamOpener _openStream;

  /// Now, in the wall-clock-UTC form of [PhoneFix.takenAtWallClock].
  final DateTime Function() _wallClockNow;

  /// A fix this accurate ends the capture: a better one changes nothing.
  final double goodEnoughMeters;

  /// The capture stops after this long, to spare the battery when the
  /// wizard is left open.
  final Duration maxDuration;

  StreamSubscription<PhoneFix>? _subscription;
  Timer? _timeout;

  /// A stream is being opened, which may be waiting on the permission prompt.
  bool _opening = false;
  bool _stopped = false;
  PhoneFix? _best;

  /// Set once the download has ended: how accurate a fix has to be to end
  /// the capture from then on, when that is less than [goodEnoughMeters]
  /// asks for.
  double? _usableMeters;

  /// The most accurate fix so far, or null when none arrived.
  PhoneFix? get bestFix => _best;

  /// Starts listening for one download. Called again for another one, it
  /// forgets the position held so far, since the phone may have moved in
  /// between, and opens a new stream: a running one may have reported all it
  /// has to say (see [geolocatorPhoneFixes]). One still being opened is
  /// waited for instead, as it may be asking for the permission. Never
  /// throws.
  Future<void> start() async {
    _best = null;
    _usableMeters = null;
    _stopped = false;
    if (_opening) return;
    _opening = true;
    final Stream<PhoneFix>? stream;
    try {
      if (_subscription != null) await _close();
      stream = await _openStream();
    } catch (e, stackTrace) {
      _log.warning(
        'Could not open the phone position stream',
        error: e,
        stackTrace: stackTrace,
      );
      return;
    } finally {
      _opening = false;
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
    if (!fix.hasKnownAccuracy) return;
    if (_wallClockNow().difference(fix.takenAtWallClock) > kPhoneFixMaxAge) {
      return;
    }
    final accuracy = fix.accuracyMeters;
    final best = _best;
    if (best == null || accuracy <= best.accuracyMeters) _best = fix;
    if (_endsCapture(accuracy)) stop();
  }

  bool _endsCapture(double accuracyMeters) =>
      accuracyMeters <= goodEnoughMeters ||
      accuracyMeters <= (_usableMeters ?? 0);

  /// The download has ended, and the phone may leave the site from now on.
  /// Stops with the best fix when that is accurate to [usableMeters], else
  /// with the first one that is: a more accurate one taken later may be from
  /// the car park.
  void settleFor(double usableMeters) {
    _usableMeters = usableMeters;
    final best = _best;
    if (best != null && _endsCapture(best.accuracyMeters)) stop();
  }

  /// Stops listening and keeps the best fix. Safe to call more than once.
  Future<void> stop() {
    _stopped = true;
    return _close();
  }

  Future<void> _close() async {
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
/// Asks for the permission only when [mayAsk] says so, and calls
/// [onDeclined] when the diver said no, so one who did is not met by the
/// prompt at every download (Android keeps reporting a declined permission
/// as askable). A permission given for one time only reads as never given
/// once it has lapsed, so a yes is not reported: the next download asks
/// again. Nor is a request that got no answer: Android drops one made while
/// another prompt is up.
///
/// The stream asks the plugin for nothing before it is listened to. The app
/// has one position stream, kept from the first request until a listener
/// cancels it, and the first caller's settings hold for everyone: one that
/// nobody listened to would reach the next surface track with settings that
/// stop once the phone is locked. While a track [isRecording] that stream
/// reports only once the phone moves, and never repeats its last position,
/// so the phone's position is asked for once beside it.
///
/// On Android with Google's Location Accuracy off, Play Services show a
/// dialog that asks for it each time, and give no position when it is
/// declined. The receiver does, so it is read from then on, and
/// [onAccuracyDeclined] is called. With [receiverOnly] it is read from the
/// start, with no dialog.
Future<Stream<PhoneFix>?> geolocatorPhoneFixes({
  bool mayAsk = false,
  void Function()? onDeclined,
  bool Function()? isRecording,
  bool receiverOnly = false,
  void Function()? onAccuracyDeclined,
}) async {
  if (!await Geolocator.isLocationServiceEnabled()) return null;
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied && mayAsk) {
    permission = await Geolocator.requestPermission();
    if (!_isGranted(permission)) onDeclined?.call();
  }
  if (!_isGranted(permission)) return null;
  return _PhoneFixSource(
    isRecording: isRecording ?? () => false,
    receiverOnly: receiverOnly,
    onAccuracyDeclined: onAccuracyDeclined,
  ).fixes;
}

bool _isGranted(LocationPermission permission) =>
    permission == LocationPermission.whileInUse ||
    permission == LocationPermission.always;

/// The plugin's positions behind [geolocatorPhoneFixes], for one listener.
class _PhoneFixSource {
  _PhoneFixSource({
    required this.isRecording,
    required bool receiverOnly,
    required this.onAccuracyDeclined,
  }) : _receiverOnly = receiverOnly {
    _controller
      ..onListen = _start
      ..onCancel = _cancel;
  }

  final bool Function() isRecording;
  final void Function()? onAccuracyDeclined;

  final _controller = StreamController<PhoneFix>();
  StreamSubscription<Position>? _positions;
  bool _receiverOnly;
  bool _cancelled = false;

  Stream<PhoneFix> get fixes => _controller.stream;

  void _start() {
    final recording = isRecording();
    _listen(closeWhenDone: !recording);
    if (recording) unawaited(_askOnce());
  }

  Future<void> _cancel() async {
    _cancelled = true;
    await _positions?.cancel();
  }

  void _listen({required bool closeWhenDone}) {
    _positions = Geolocator.getPositionStream(locationSettings: _settings())
        .listen(
          _add,
          onError: (Object error, StackTrace stackTrace) =>
              _failed(error, stackTrace, closeWhenDone: closeWhenDone),
          onDone: closeWhenDone ? _controller.close : null,
        );
  }

  LocationSettings _settings({Duration? timeLimit}) =>
      _receiverOnly && _isAndroid
      ? AndroidSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
          forceLocationManager: true,
        )
      : LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeLimit);

  void _add(Position position) {
    if (!_cancelled) _controller.add(phoneFixFromPosition(position));
  }

  Future<void> _failed(
    Object error,
    StackTrace stackTrace, {
    required bool closeWhenDone,
  }) async {
    if (error is! LocationServiceDisabledException) {
      _controller.addError(error, stackTrace);
      return;
    }
    // Cancelled first: until then the plugin gives this stream again.
    await _positions?.cancel();
    final reopen = await _declinedAccuracy();
    if (_cancelled) return;
    if (reopen) {
      _listen(closeWhenDone: closeWhenDone);
    } else {
      _controller.addError(error, stackTrace);
      if (closeWhenDone) unawaited(_controller.close());
    }
  }

  /// Whether a [LocationServiceDisabledException] means only that Play
  /// Services give no position: location itself is on. From then on the
  /// receiver is read.
  Future<bool> _declinedAccuracy() async {
    if (_receiverOnly || !_isAndroid) return false;
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    _receiverOnly = true;
    onAccuracyDeclined?.call();
    return true;
  }

  /// Adds the position the phone gives when asked once. Failing to give one
  /// leaves the stream running.
  Future<void> _askOnce() async {
    try {
      _add(await _currentPosition());
    } catch (e, stackTrace) {
      _log.warning(
        'No position beside the running recording',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<Position> _currentPosition() async {
    Future<Position> ask() => Geolocator.getCurrentPosition(
      locationSettings: _settings(timeLimit: _currentPositionTimeout),
    );
    try {
      return await ask();
    } on LocationServiceDisabledException {
      if (!await _declinedAccuracy()) rethrow;
      return ask();
    }
  }

  static bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;
}
