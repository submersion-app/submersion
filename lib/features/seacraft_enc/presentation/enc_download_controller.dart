import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_route_reader.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_protocol.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_route_listing.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

final _log = LoggerService.forClass(EncDownloadController);

/// Where the download page stands.
enum EncDownloadPhase {
  /// Checking Bluetooth and permissions.
  preparing,

  /// Bluetooth is off, not permitted or missing ([EncDownloadController.bluetooth]).
  bluetoothUnavailable,

  /// Looking for consoles.
  scanning,

  /// Connecting to the chosen console and reading its file list.
  connecting,

  /// Could not connect or list; the diver can scan again.
  connectFailed,

  /// The routes are listed; downloads may be running.
  connected,

  /// The link dropped after the routes were listed.
  disconnected,
}

/// Where one route's download stands.
enum EncRouteStatus { waiting, downloading, ready, saved, failed }

/// Why a route's download failed, in the terms the diver can act on.
enum EncFailure {
  /// A block arrived damaged or the file came short: trying again usually
  /// works.
  damaged,

  /// The console stopped answering mid-transfer.
  noAnswer,

  /// The Bluetooth link went away.
  connectionLost,

  /// Anything else.
  other,
}

/// One route's download.
class EncRouteDownload {
  final EncRouteStatus status;

  /// Bytes received so far, of the route's [EncRoute.totalBytes].
  final int received;

  /// The console's files as a bundle, once [status] is
  /// [EncRouteStatus.ready] or later.
  final Uint8List? bundle;

  final Object? error;

  /// Why the download failed, once [status] is [EncRouteStatus.failed].
  final EncFailure? failure;

  /// When the recording began (its first record, in UTC), once the route is
  /// downloaded; null when its file holds no readable record. The console's
  /// listing has no dates, so a route shows one only from here on.
  final DateTime? recordedAt;

  const EncRouteDownload(
    this.status, {
    this.received = 0,
    this.bundle,
    this.error,
    this.failure,
    this.recordedAt,
  });
}

/// [error] from a failed route as an [EncFailure]; [linkClosed] tells a
/// dropped link that surfaced as some other error.
EncFailure encFailureOf(Object error, {required bool linkClosed}) {
  if (error is EncConnectionClosedException || linkClosed) {
    return EncFailure.connectionLost;
  }
  if (error is EncTimeoutException) return EncFailure.noAnswer;
  if (error is EncProtocolException) return EncFailure.damaged;
  return EncFailure.other;
}

/// The download page's state (design spec
/// 2026-12-09-seacraft-enc-ble-import-design.md, D8 to D11, D14): finds a
/// console, lists its routes with a preselection, downloads the chosen ones
/// one after another, and holds each finished route until the diver has
/// reviewed it. Owned by the page and disposed with it.
class EncDownloadController extends ChangeNotifier {
  EncDownloadController({
    required EncConsoleConnector connector,
    required Future<Map<String, Set<int>>> Function() storedPointCounts,
    EncSession Function(EncTransport transport)? sessionFor,
    Duration scanStopLimit = const Duration(seconds: 5),
  }) : _connector = connector,
       _storedPointCounts = storedPointCounts,
       _sessionFor = sessionFor ?? EncSession.new,
       _scanStopLimit = scanStopLimit;

  final EncConsoleConnector _connector;
  final Future<Map<String, Set<int>>> Function() _storedPointCounts;
  final EncSession Function(EncTransport transport) _sessionFor;

  /// How long a scan's stop is waited for before the next step goes ahead
  /// anyway: a radio that never answers must not leave the page searching
  /// or connecting for good. A stop that answers after the next scan began
  /// does not end that scan: the connector starts it again.
  final Duration _scanStopLimit;

  EncDownloadPhase _phase = EncDownloadPhase.preparing;
  EncBluetoothState? _bluetooth;
  final List<EncConsoleSighting> _consoles = [];
  EncConsoleSighting? _console;
  List<EncRoute> _routes = const [];
  Map<String, Set<int>> _stored = const {};
  final Set<String> _selected = {};
  final Map<String, EncRouteDownload> _downloads = {};
  Object? _error;

  StreamSubscription<EncConsoleSighting>? _scan;

  /// Completes once every scan stopped so far has stopped. Cancelling asks
  /// the radio to stop, which some platforms must finish before another scan
  /// may start.
  Future<void> _scanStopped = Future<void>.value();

  /// Bumped by each stop, so a start that waited on one knows whether a later
  /// stop (another start, a connect, close) has overtaken it.
  int _scanGeneration = 0;
  EncConsoleConnection? _connection;
  EncSession? _session;
  bool _downloading = false;
  bool _stopRequested = false;
  bool _disposed = false;

  EncDownloadPhase get phase => _phase;
  EncBluetoothState? get bluetooth => _bluetooth;
  List<EncConsoleSighting> get consoles => List.unmodifiable(_consoles);
  EncConsoleSighting? get console => _console;
  List<EncRoute> get routes => _routes;
  Set<String> get selected => Set.unmodifiable(_selected);
  Object? get error => _error;
  EncRouteDownload? downloadOf(String number) => _downloads[number];
  bool isImported(EncRoute route) => isEncRouteImported(route, _stored);

  /// True while a download runs or waits.
  bool get isDownloading => _downloading;

  /// True when every route that [isSelectable] is selected (and there is at
  /// least one).
  bool get allSelected {
    final selectable = _routes.where(isSelectable);
    return selectable.isNotEmpty &&
        selectable.every((r) => _selected.contains(r.number));
  }

  /// True while leaving would lose something: a download running or
  /// waiting, or a downloaded route not yet saved (D14).
  bool get hasUnfinishedWork =>
      _downloading ||
      _downloads.values.any((d) => d.status == EncRouteStatus.ready);

  /// True when connecting [sighting] would drop routes downloaded and not
  /// yet reviewed: they belong to another console, and route numbers repeat
  /// on every console, so [connect] cannot keep them. The page asks first.
  bool wouldDropUnreviewed(EncConsoleSighting sighting) {
    final current = _console;
    return current != null &&
        current.deviceId != sighting.deviceId &&
        _downloads.values.any((d) => d.status == EncRouteStatus.ready);
  }

  /// Checks Bluetooth and starts looking for consoles.
  Future<void> start() async {
    _set(EncDownloadPhase.preparing);
    final state = await _connector.prepare();
    if (_disposed) return;
    _bluetooth = state;
    if (state != EncBluetoothState.ready) {
      _set(EncDownloadPhase.bluetoothUnavailable);
      return;
    }
    await _startScan();
  }

  Future<void> _startScan() async {
    _consoles.clear();
    _error = null;
    _set(EncDownloadPhase.scanning);
    final stopped = _stopScan();
    final generation = _scanGeneration;
    await stopped;
    if (_disposed || generation != _scanGeneration) return;
    _scan = _connector.scan().listen(
      (sighting) {
        _consoles.add(sighting);
        _notify();
      },
      onError: (Object e) {
        _log.warning('Console scan failed: $e');
        _error = e;
        _notify();
      },
    );
  }

  /// Stops the running scan, after any stop already under way.
  Future<void> _stopScan() {
    _scanGeneration++;
    final previous = _scan;
    _scan = null;
    return _scanStopped = _scanStopped.then((_) async {
      try {
        await previous?.cancel().timeout(_scanStopLimit);
      } catch (e) {
        _log.warning('Console scan stop failed: $e');
      }
    });
  }

  /// Scans again after a failed or dropped connection.
  Future<void> rescan() async {
    await _closeLink();
    await _startScan();
  }

  /// Connects [sighting] and reads its routes.
  Future<void> connect(EncConsoleSighting sighting) async {
    // A second tap on a console while the first connect runs: one link only.
    if (_phase == EncDownloadPhase.connecting) return;
    // Route numbers repeat on every console: another console's downloads
    // would show on this one's routes.
    if (_console != null && _console!.deviceId != sighting.deviceId) {
      _downloads.clear();
    }
    _console = sighting;
    _error = null;
    // Set before the first await, so the console list is gone by the next
    // frame and a second tap cannot land on it.
    _set(EncDownloadPhase.connecting);
    await _stopScan();
    try {
      final connection = await _connector.connect(sighting.deviceId);
      if (_disposed) {
        await connection.close();
        return;
      }
      _connection = connection;
      final session = _session = _sessionFor(connection);
      final entries = await session.list();
      _stored = await _storedPointCounts();
      if (_disposed) return;
      _routes = encRoutesFrom(entries);
      // A route still held from before the link dropped (downloaded, not yet
      // reviewed) is not offered again.
      final preselected = preselectedEncRoutes(_routes, _stored);
      _selected
        ..clear()
        ..addAll([
          for (final route in _routes)
            if (preselected.contains(route.number) && isSelectable(route))
              route.number,
        ]);
      _set(EncDownloadPhase.connected);
    } catch (e, stackTrace) {
      // The page closed during the listing: its close cancelled the list,
      // which is no failure to report.
      if (_disposed) return;
      _log.error('Console connect failed', error: e, stackTrace: stackTrace);
      await _closeLink();
      _error = e;
      _set(EncDownloadPhase.connectFailed);
    }
  }

  /// Whether route [number] can be selected: it has a recording and is not
  /// downloaded or being downloaded (a failed one can be tried again).
  bool isSelectable(EncRoute route) {
    if (!route.hasRecording) return false;
    final download = _downloads[route.number];
    return download == null || download.status == EncRouteStatus.failed;
  }

  /// Selects or deselects route [number] when it [isSelectable].
  void toggle(String number) {
    final route = _routes.where((r) => r.number == number).firstOrNull;
    if (route == null || !isSelectable(route)) return;
    if (_downloading) return;
    if (!_selected.remove(number)) _selected.add(number);
    _notify();
  }

  /// Selects every route that [isSelectable].
  void selectAll() {
    if (_downloading) return;
    _selected.addAll([
      for (final route in _routes)
        if (isSelectable(route)) route.number,
    ]);
    _notify();
  }

  /// Clears the selection.
  void selectNone() {
    if (_downloading) return;
    _selected.clear();
    _notify();
  }

  /// Stops the download after the block in flight and drops the routes
  /// still waiting; routes already downloaded stay, and the console stays
  /// connected. The stopped and waiting routes go back to the selection.
  void stop() {
    if (!_downloading) return;
    _stopRequested = true;
    _session?.cancel();
    _notify();
  }

  /// Downloads every selected route not yet downloaded, one after another,
  /// in the order they are listed.
  Future<void> downloadSelected() async {
    if (_downloading) return;
    final queue = [
      for (final route in _routes)
        if (_selected.contains(route.number) &&
            (_downloads[route.number]?.status ?? EncRouteStatus.failed) ==
                EncRouteStatus.failed)
          route,
    ];
    if (queue.isEmpty) return;
    for (final route in queue) {
      _downloads[route.number] = const EncRouteDownload(EncRouteStatus.waiting);
    }
    _downloading = true;
    _stopRequested = false;
    _notify();
    try {
      for (final route in queue) {
        if (_disposed || _session == null || _stopRequested) break;
        await _download(route);
      }
    } finally {
      _downloading = false;
      _stopRequested = false;
      // A route still waiting when the link went away goes back to the
      // selection.
      _downloads.removeWhere((_, d) => d.status == EncRouteStatus.waiting);
      _notify();
    }
  }

  Future<void> _download(EncRoute route) async {
    final session = _session!;
    var before = 0;
    void progress(int received) {
      _downloads[route.number] = EncRouteDownload(
        EncRouteStatus.downloading,
        received: before + received,
      );
      _notify();
    }

    progress(0);
    try {
      final dat = await session.readRoute(
        route.number,
        expectedSize: route.datSize,
        onProgress: progress,
      );
      before = dat.length;
      Uint8List? loc;
      if ((route.locSize ?? 0) > 0) {
        loc = await session.readFile(
          route.locName,
          expectedSize: route.locSize!,
          onProgress: progress,
        );
        before += loc.length;
      }
      Uint8List? settings;
      if ((route.settingsSize ?? 0) > 0) {
        settings = await session.readFile(
          route.settingsName,
          expectedSize: route.settingsSize!,
          onProgress: progress,
        );
      }
      final bundle = SeacraftEncBundle(
        routeNumber: route.number,
        dat: dat,
        loc: loc,
        settings: settings,
      ).encode();
      _downloads[route.number] = EncRouteDownload(
        EncRouteStatus.ready,
        received: route.totalBytes,
        bundle: bundle,
        recordedAt: _recordedAt(dat),
      );
      _selected.remove(route.number);
    } on EncCancelledException {
      _downloads.remove(route.number);
    } catch (e, stackTrace) {
      _log.error(
        'Downloading route ${route.number} failed',
        error: e,
        stackTrace: stackTrace,
      );
      // A dropped link often shows first as a failed write rather than as
      // the closed notifications.
      final linkClosed = _connection?.isClosed ?? false;
      _downloads[route.number] = EncRouteDownload(
        EncRouteStatus.failed,
        error: e,
        failure: encFailureOf(e, linkClosed: linkClosed),
      );
      if (e is EncConnectionClosedException || linkClosed) {
        await _closeLink();
        _set(EncDownloadPhase.disconnected);
      }
    }
    _notify();
  }

  static DateTime? _recordedAt(Uint8List dat) {
    try {
      return seacraftEncUtcSpan(dat).first;
    } on Object {
      // Too short or unreadable: the review page says so; the row just
      // shows no date.
      return null;
    }
  }

  /// Marks route [number] as saved after its review and refreshes which
  /// routes are in the log.
  Future<void> markSaved(String number) async {
    final download = _downloads[number];
    if (download == null) return;
    _downloads[number] = EncRouteDownload(
      EncRouteStatus.saved,
      received: download.received,
      recordedAt: download.recordedAt,
    );
    _notify();
    try {
      final stored = await _storedPointCounts();
      if (_disposed) return;
      _stored = stored;
      _notify();
    } catch (e, stackTrace) {
      _log.error(
        'Refreshing the stored routes failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Stops any download, tells the console to stop and disconnects.
  Future<void> close() async {
    await _stopScan();
    await _closeLink();
  }

  Future<void> _closeLink() async {
    final session = _session;
    final connection = _connection;
    _session = null;
    _connection = null;
    // close() lets a running transfer end before it resets the console.
    await session?.close();
    await connection?.close();
  }

  void _set(EncDownloadPhase phase) {
    _phase = phase;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(close());
    super.dispose();
  }
}
