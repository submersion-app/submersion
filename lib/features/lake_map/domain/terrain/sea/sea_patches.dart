import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';

/// One of the sharper grids a place can have around it: a square
/// [spanMeters] wide, of at most [maxCells] cells a side.
class SeaPatchStage {
  const SeaPatchStage({required this.spanMeters, required this.maxCells});

  final double spanMeters;
  final int maxCells;

  @override
  bool operator ==(Object other) =>
      other is SeaPatchStage &&
      other.spanMeters == spanMeters &&
      other.maxCells == maxCells;

  @override
  int get hashCode => Object.hash(spanMeters, maxCells);

  @override
  String toString() => 'SeaPatchStage($spanMeters m, $maxCells cells)';
}

/// Asks for the grid of [stage] around the place. May fail by throwing.
typedef SeaPatchLoader = Future<SeaSquareAnswer> Function(SeaPatchStage stage);

/// The sharper depth grids one sea view holds around its place, and their
/// loading.
///
/// A place whose own square comes from a source with data finer than the
/// square's cells can show more close up. Once the camera is reported and
/// has rested for [settle], the narrowest stage that fits is asked for:
/// the camera within the stage's span of the point it looks at, and that
/// point within half the span of the place, so the patch about fills the
/// view and lies under it. One request at a time. Stages loaded stay for
/// the life of the view.
///
/// Nothing is asked for on opening, because nothing is reported then: a
/// view reports its camera only once the diver has steered it (see
/// `TerrainTileSource.lookAt`). So every report counts, the first as well,
/// which may be the only one a single step of the wheel sends.
///
/// A patch is held only if it comes from a source patches sharpen and its
/// cells are closer than the own square's. Otherwise a lesser source
/// answered, for one that is down or that had too little to give there,
/// and drawn on top it would hide the better data. Its cells may well be
/// the smaller ones: a coarse survey can be served on a close grid. That
/// stage is then left alone by this view, as is one the cache says does
/// not exist: asking again would run the whole chain of sources again.
/// The next wider stage that fits is tried in its place, once.
/// Only a request without any answer is repeated, after 1, 2, 4 ... up to
/// 60 seconds.
class SeaPatches {
  SeaPatches({
    required this.place,
    required this.stages,
    required SeaPatchLoader load,
    required this.settle,
    required SeaGrid? Function() ownGrid,
    required bool Function(String sourceId) sharpens,
    this.onChanged,
  }) : _load = load,
       _ownGrid = ownGrid,
       _sharpens = sharpens;

  /// The place the patches lie around.
  final SeaCell place;

  /// From the widest to the narrowest.
  final List<SeaPatchStage> stages;
  final SeaPatchLoader _load;

  /// How long the camera rests before a patch is asked for.
  final Duration settle;

  /// The place's own grid, while it is held; null otherwise.
  final SeaGrid? Function() _ownGrid;

  /// Whether a source has data finer than a base square's cells, so that
  /// a patch from it shows more. Asked of the own grid's source before a
  /// patch is requested, and of a patch's before it is held.
  final bool Function(String sourceId) _sharpens;

  /// Called after a patch came (see [takeChanged]) and when [loading]
  /// ends. Not for a retry that fails again: a view at rest stays at rest.
  final void Function()? onChanged;

  final Map<int, SeaGrid> _held = {};

  /// Stages this view no longer asks for: no gain, or not there.
  final Set<int> _done = {};
  final Map<int, ({int count, DateTime retryAt})> _failed = {};
  final List<LakeBbox> _changed = [];

  /// Whether a request is under way.
  bool _asking = false;

  /// Whether that request is the first for its stage, not one made again
  /// after a failure.
  bool _fresh = false;
  Timer? _settle;
  Timer? _retry;
  bool _closed = false;
  ({double lat, double lon, double range})? _look;

  /// Whether a patch is being asked for the first time, which a view shows
  /// as loading. The retry of a request that failed is not shown: retries
  /// go on while the camera stays, and each would wake a view at rest only
  /// to say that nothing has changed.
  bool get loading => !_closed && _asking && _fresh;

  /// The patches to draw, the widest first.
  List<SeaGrid> get held => [for (var i = 0; i < stages.length; i++) ?_held[i]];

  /// The boxes of the patches that came since the last call.
  List<LakeBbox> takeChanged() {
    final out = [..._changed];
    _changed.clear();
    return out;
  }

  /// Told where the camera looks and how far it is from that point,
  /// whenever it has moved.
  void lookAt({
    required double latitude,
    required double longitude,
    required double rangeMeters,
  }) {
    if (_closed ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        !rangeMeters.isFinite) {
      return;
    }
    _look = (lat: latitude, lon: longitude, range: rangeMeters);
    _settle?.cancel();
    _settle = Timer(settle, () {
      _settle = null;
      _weigh();
    });
  }

  /// Asks for the stage the last look calls for, if there is one to ask
  /// for now.
  void _weigh() {
    if (_closed) return;
    _retry?.cancel();
    _retry = null;
    final own = _ownGrid();
    final stage = _stageFor(_look);
    if (own == null || stage == null || _asking) return;
    if (!_sharpens(own.sourceId)) return;
    if (_held.containsKey(stage) || _done.contains(stage)) return;
    final retryAt = _failed[stage]?.retryAt, now = clock.now();
    if (retryAt != null && retryAt.isAfter(now)) {
      _retry = Timer(retryAt.difference(now), _weigh);
      return;
    }
    unawaited(_ask(stage, own));
  }

  /// The narrowest stage that fits [look] and has not come to nothing;
  /// null when none does. A stage that is done with leaves the next wider
  /// one to try, or a camera that stays close would get no patch at all.
  int? _stageFor(({double lat, double lon, double range})? look) {
    if (look == null) return null;
    final north = (look.lat - place.lat) * kMetersPerDegree;
    final east =
        (look.lon - place.lon) *
        kMetersPerDegree *
        math.cos(place.lat * math.pi / 180);
    final away = math.sqrt(north * north + east * east);
    for (var i = stages.length - 1; i >= 0; i--) {
      final span = stages[i].spanMeters;
      if (_done.contains(i)) continue;
      if (look.range <= span && away <= span / 2) return i;
    }
    return null;
  }

  Future<void> _ask(int stage, SeaGrid own) async {
    _asking = true;
    final fresh = _fresh = !_failed.containsKey(stage);
    SeaSquareAnswer answer;
    try {
      answer = await _load(stages[stage]);
    } on Object {
      answer = const SeaSquareAnswer(null, settled: false);
    }
    _asking = false;
    if (_closed) return;
    final before = _changed.length;
    _take(stage, answer, own);
    // Another stage may have come due while this one loaded. A camera that
    // is still moving is weighed when it rests.
    if (_settle == null) _weigh();
    // News when a patch came, and when a request the view shows as loading
    // has ended: the view may be at rest, still showing it.
    if (_changed.length > before || fresh) onChanged?.call();
  }

  /// The place's own grid has arrived, or gone. If the diver steered and
  /// rested before it came, the patch that look called for is asked for
  /// now.
  void ownGridChanged() {
    if (_settle == null) _weigh();
  }

  void _take(int stage, SeaSquareAnswer answer, SeaGrid own) {
    final grid = answer.grid;
    if (grid == null && !answer.settled) {
      final count = (_failed[stage]?.count ?? 0) + 1;
      final seconds = math.min(60, 1 << math.min(count - 1, 6));
      _failed[stage] = (
        count: count,
        retryAt: clock.now().add(Duration(seconds: seconds)),
      );
      return;
    }
    _failed.remove(stage);
    final patch = grid == null
        ? null
        : SeaGrid(grid, SeaGridKind.patch, level: stage);
    if (patch == null ||
        !_sharpens(patch.sourceId) ||
        patch.cellMeters >= own.cellMeters) {
      _done.add(stage);
      return;
    }
    _held[stage] = patch;
    _changed.add(patch.footprint);
  }

  /// Ends the loading: nothing is asked for, held or reported from here on,
  /// and an answer still on its way is dropped.
  void close() {
    _closed = true;
    _settle?.cancel();
    _retry?.cancel();
    _held.clear();
    _changed.clear();
  }
}
