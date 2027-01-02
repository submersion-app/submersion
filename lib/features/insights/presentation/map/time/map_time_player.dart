import 'dart:async';

/// The least time Play shows each step for.
const Duration kMapTimePlayFloor = Duration(milliseconds: 700);

/// How often a step that is due looks again for the map to have caught up.
const Duration _settlePoll = Duration(milliseconds: 100);

/// Runs the Insights map's time slider forward, one step at a time. It owns
/// the clock and nothing else: [advance] takes the next step, and [settled]
/// says whether the map has drawn the last one, so the handles never run
/// ahead of what the map shows.
class MapTimePlayer {
  MapTimePlayer({
    required this.advance,
    required this.settled,
    required this.onChanged,
  });

  /// Takes the next step; false when it was the last.
  final bool Function() advance;
  final bool Function() settled;

  /// Called when Play starts or stops.
  final void Function() onChanged;

  Timer? _timer;

  bool get playing => _timer != null;

  void start() {
    if (playing) return;
    _timer = Timer(kMapTimePlayFloor, _tick);
    onChanged();
  }

  void stop() {
    if (!playing) return;
    dispose();
    onChanged();
  }

  /// Stops without telling anyone, for a slider that is going away.
  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  void _tick() {
    if (!settled()) {
      _timer = Timer(_settlePoll, _tick);
      return;
    }
    // Set before the step is taken: what hears of the step may stop Play.
    _timer = Timer(kMapTimePlayFloor, _tick);
    if (!advance()) stop();
  }
}
