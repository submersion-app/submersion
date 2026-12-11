import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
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

/// One route's download.
class EncRouteDownload {
  final EncRouteStatus status;

  /// Bytes received so far, of the route's [EncRoute.totalBytes].
  final int received;

  /// The console's files as a bundle, once [status] is
  /// [EncRouteStatus.ready] or later.
  final Uint8List? bundle;

  final Object? error;

  const EncRouteDownload(
    this.status, {
    this.received = 0,
    this.bundle,
    this.error,
  });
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
  }) : _connector = connector,
       _storedPointCounts = storedPointCounts,
       _sessionFor = sessionFor ?? EncSession.new;

  final EncConsoleConnector _connector;
  final Future<Map<String, Set<int>>> Function() _storedPointCounts;
  final EncSession Function(EncTransport transport) _sessionFor;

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
  EncConsoleConnection? _connection;
  EncSession? _session;
  bool _downloading = false;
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

  /// True while leaving would lose something: a download running or
  /// waiting, or a downloaded route not yet saved (D14).
  bool get hasUnfinishedWork =>
      _downloading ||
      _downloads.values.any((d) => d.status == EncRouteStatus.ready);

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
    _startScan();
  }

  void _startScan() {
    _consoles.clear();
    _error = null;
    _set(EncDownloadPhase.scanning);
    _scan?.cancel();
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

  /// Scans again after a failed or dropped connection.
  Future<void> rescan() async {
    await _closeLink();
    _startScan();
  }

  /// Connects [sighting] and reads its routes.
  Future<void> connect(EncConsoleSighting sighting) async {
    await _scan?.cancel();
    _scan = null;
    // Route numbers repeat on every console: another console's downloads
    // would show on this one's routes.
    if (_console != null && _console!.deviceId != sighting.deviceId) {
      _downloads.clear();
    }
    _console = sighting;
    _error = null;
    _set(EncDownloadPhase.connecting);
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
      _selected
        ..clear()
        ..addAll(preselectedEncRoutes(_routes, _stored));
      _set(EncDownloadPhase.connected);
    } catch (e, stackTrace) {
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

  /// Downloads every selected route not yet downloaded, one after another.
  Future<void> downloadSelected() async {
    if (_downloading) return;
    final queue = [
      for (final route in _routes.reversed)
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
    _notify();
    try {
      for (final route in queue) {
        if (_disposed || _session == null) break;
        await _download(route);
      }
    } finally {
      _downloading = false;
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
      _downloads[route.number] = EncRouteDownload(
        EncRouteStatus.failed,
        error: e,
      );
      // A dropped link often shows first as a failed write rather than as
      // the closed notifications.
      if (e is EncConnectionClosedException ||
          (_connection?.isClosed ?? false)) {
        await _closeLink();
        _set(EncDownloadPhase.disconnected);
      }
    }
    _notify();
  }

  /// Marks route [number] as saved after its review and refreshes which
  /// routes are in the log.
  Future<void> markSaved(String number) async {
    final download = _downloads[number];
    if (download == null) return;
    _downloads[number] = EncRouteDownload(
      EncRouteStatus.saved,
      received: download.received,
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
    await _scan?.cancel();
    _scan = null;
    await _closeLink();
  }

  Future<void> _closeLink() async {
    final session = _session;
    final connection = _connection;
    _session = null;
    _connection = null;
    if (session != null) {
      session.cancel();
      try {
        await session.reset();
      } catch (_) {
        // The link is already gone.
      }
      await session.dispose();
    }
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
