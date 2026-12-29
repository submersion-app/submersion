import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';

/// A cell of the bathymetry cache: the corner its 8 km square is keyed by.
typedef SeaCell = ({double lat, double lon});

/// What asking for a square's depth grid came back with.
class SeaSquareAnswer {
  const SeaSquareAnswer(this.grid, {required this.settled});

  /// The grid, null without one.
  final BathymetryGrid? grid;

  /// Whether asking again would give the same: a cached grid, or no water
  /// there at all. A grid that is not settled was served provisionally, and
  /// no grid and not settled is a failure, to be asked for again later.
  final bool settled;
}

/// Asks for the depth grid of the square at [cell]. May fail by throwing.
typedef SeaSquareLoader = Future<SeaSquareAnswer> Function(SeaCell cell);

/// The squares to hold around a looked-at point, nearest first.
typedef SeaLattice = List<SeaCell> Function(double latitude, double longitude);

/// Where a view's own square stands.
enum SeaHomeState {
  /// Asked for, never answered.
  pending,

  /// Its grid is held.
  held,

  /// There is no water there.
  dry,

  /// Its last request gave no definite answer; it is asked again.
  failed,
}

/// How far the looked-at point has to move, from where the view opened or
/// last grew, before the squares around it are asked for. A view's first
/// frames and the fitting of its start pose move the point a little, and
/// must cost the bathymetry services nothing.
const double kSeaRegrowMeters = 500;

/// The depth squares one sea view holds, and their loading.
///
/// A view opens on the place's own square ([home]) alone. Once the camera
/// has looked somewhere else and rested for [settle], the squares [lattice]
/// gives around that point are asked for, at most [maxInFlight] at a time,
/// and those it no longer gives are let go. Somewhere else is counted from
/// where the view opens looking: the `start` given, since a view reports
/// its camera only once the diver has steered it, and one step can carry
/// it far in a single frame. Without a `start` the first report stands in. The free bathymetry services
/// ask clients to go easy on them, so a square is asked for once while its
/// answer is held, and one without a definite answer only again after 1, 2,
/// 4 ... up to 60 seconds, counted per square.
///
/// A square let go is asked for again when the camera comes back. That
/// costs the services nothing where the loader answers from what it has
/// (the cache, or a provisional grid it remembers; see `seaSquareLoader`).
class SeaSquares {
  SeaSquares({
    required this.home,
    required SeaSquareLoader load,
    required SeaLattice lattice,
    required this.settle,
    required this.maxInFlight,
    this.regrowMeters = kSeaRegrowMeters,
    SeaCell? start,
    this.onChanged,
  }) : _load = load,
       _lattice = lattice,
       _first = start {
    _pump();
  }

  /// The place's own square: always wanted, never let go.
  final SeaCell home;
  final SeaSquareLoader _load;
  final SeaLattice _lattice;

  /// How long the camera rests before squares are asked for.
  final Duration settle;

  /// The most squares loading at once.
  final int maxInFlight;
  final double regrowMeters;

  /// Called after a grid came or went (see [takeChanged]), after every
  /// answer for [home], which changes [homeState], and when [loading] ends.
  /// Not for a retry that fails again: a view at rest stays at rest.
  final void Function()? onChanged;

  /// The squares to hold, [home] first.
  late List<SeaCell> _wanted = [home];
  final Map<SeaCell, SeaGrid> _held = {};

  /// Squares known to have no water.
  final Set<SeaCell> _dry = {};

  final Map<SeaCell, ({int count, DateTime retryAt})> _failed = {};
  final Set<SeaCell> _inFlight = {};

  /// Of those in flight, the ones asked for the first time, not again
  /// after a failure.
  final Set<SeaCell> _fresh = {};
  final List<LakeBbox> _changed = [];
  final Completer<void> _homeAnswered = Completer();

  /// The request for [home] under way, if one is.
  Completer<void>? _homeAsking;
  Timer? _settle;
  Timer? _retry;
  bool _closed = false;

  /// Where the view looks as it opens (the `start` it was given, or else
  /// its first report), and where it looked when it last grew.
  SeaCell? _first;
  SeaCell? _grownAt;

  /// The grids to draw: the place's own first, then the lattice squares,
  /// nearest the last looked-at point first.
  List<SeaGrid> get held => [for (final cell in _wanted) ?_held[cell]];

  /// Whether a square is being asked for the first time, which a view
  /// shows as loading. The retry of one that failed is not shown: retries
  /// go on for as long as the view is open, and each would wake a view at
  /// rest only to say that nothing has changed.
  bool get loading => !_closed && _fresh.isNotEmpty;

  /// The place's own grid, while it is held.
  SeaGrid? get ownGrid => _held[home];

  SeaHomeState get homeState {
    if (_held.containsKey(home)) return SeaHomeState.held;
    if (_dry.contains(home)) return SeaHomeState.dry;
    return _failed.containsKey(home)
        ? SeaHomeState.failed
        : SeaHomeState.pending;
  }

  /// Completes with the first answer of any kind for [home], and when the
  /// view closes.
  Future<void> get homeAnswered => _homeAnswered.future;

  /// Completes with the answer to the request for [home] now under way, of
  /// whatever kind, and when the view closes; null while none is (the
  /// square is known, or waits out its back-off).
  Future<void>? get homeAsking => _homeAsking?.future;

  /// The boxes of the grids that came or went since the last call.
  List<LakeBbox> takeChanged() {
    final out = [..._changed];
    _changed.clear();
    return out;
  }

  /// Told where the camera looks, whenever it has moved.
  void lookAt({required double latitude, required double longitude}) {
    // A camera in a broken pose gives no point to grow around.
    if (_closed || !latitude.isFinite || !longitude.isFinite) return;
    final at = (lat: latitude, lon: longitude);
    final from = _grownAt ?? _first;
    if (from == null) {
      _first = at;
      return;
    }
    _settle?.cancel();
    _settle = null;
    // Back where it was: a rest now would grow for a point already left.
    if (_metersBetween(from, at) <= regrowMeters) return;
    _settle = Timer(settle, () {
      _settle = null;
      _grownAt = at;
      _grow(at);
    });
  }

  void _grow(SeaCell at) {
    _wanted = [
      home,
      for (final cell in _lattice(at.lat, at.lon))
        if (cell != home) cell,
    ];
    final wanted = _wanted.toSet();
    final before = _changed.length;
    for (final cell in _held.keys.toList()) {
      if (!wanted.contains(cell)) _changed.add(_held.remove(cell)!.footprint);
    }
    _pump();
    if (_changed.length > before) onChanged?.call();
  }

  /// Asks for the wanted squares that have no answer, nearest first, and
  /// sets the timer for the next one whose back-off is still running.
  void _pump() {
    if (_closed) return;
    _retry?.cancel();
    _retry = null;
    final now = clock.now();
    DateTime? due;
    for (final cell in _wanted) {
      if (_held.containsKey(cell) ||
          _dry.contains(cell) ||
          _inFlight.contains(cell)) {
        continue;
      }
      final retryAt = _failed[cell]?.retryAt;
      if (retryAt != null && retryAt.isAfter(now)) {
        if (due == null || retryAt.isBefore(due)) due = retryAt;
        continue;
      }
      if (_inFlight.length < maxInFlight) unawaited(_ask(cell));
    }
    if (due != null) _retry = Timer(due.difference(now), _pump);
  }

  Future<void> _ask(SeaCell cell) async {
    _inFlight.add(cell);
    if (!_failed.containsKey(cell)) _fresh.add(cell);
    final asking = cell == home ? _homeAsking = Completer() : null;
    SeaSquareAnswer answer;
    try {
      answer = await _load(cell);
    } on Object {
      answer = const SeaSquareAnswer(null, settled: false);
    }
    _inFlight.remove(cell);
    final fresh = _fresh.remove(cell);
    if (_closed) return;
    final before = _changed.length;
    _take(cell, answer);
    if (asking != null) {
      _homeAsking = null;
      asking.complete();
      if (!_homeAnswered.isCompleted) _homeAnswered.complete();
    }
    _pump();
    // News when a grid came, for the place's own square whatever it heard,
    // and when the last request a view shows as loading has ended: the
    // view may be at rest, still showing it.
    if (_changed.length > before || cell == home || (fresh && _fresh.isEmpty)) {
      onChanged?.call();
    }
  }

  void _take(SeaCell cell, SeaSquareAnswer answer) {
    final grid = answer.grid;
    if (grid == null) {
      if (answer.settled) {
        _failed.remove(cell);
        _dry.add(cell);
        return;
      }
      final count = (_failed[cell]?.count ?? 0) + 1;
      final seconds = math.min(60, 1 << math.min(count - 1, 6));
      _failed[cell] = (
        count: count,
        retryAt: clock.now().add(Duration(seconds: seconds)),
      );
      return;
    }
    _failed.remove(cell);
    final sea = SeaGrid(
      grid,
      cell == home ? SeaGridKind.place : SeaGridKind.lattice,
    );
    // The camera may have left the square while it loaded.
    if (!_wanted.contains(cell)) return;
    _held[cell] = sea;
    _changed.add(sea.footprint);
  }

  /// Ends the view's loading: nothing is asked for, held or reported from
  /// here on, and an answer still on its way is dropped.
  void close() {
    _closed = true;
    _settle?.cancel();
    _retry?.cancel();
    _held.clear();
    _changed.clear();
    _homeAsking?.complete();
    _homeAsking = null;
    if (!_homeAnswered.isCompleted) _homeAnswered.complete();
  }
}

double _metersBetween(SeaCell a, SeaCell b) {
  final north = (b.lat - a.lat) * kMetersPerDegree;
  final east =
      (b.lon - a.lon) * kMetersPerDegree * math.cos(a.lat * math.pi / 180);
  return math.sqrt(north * north + east * east);
}
