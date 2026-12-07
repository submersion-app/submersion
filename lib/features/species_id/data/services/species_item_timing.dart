import 'dart:async';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';

/// How long each step of looking at one photo or video took, written as one
/// line to the debug log (issue #5406), so a slow run over many dives can be
/// told apart from a log: fetching, decoding, the models, or writing.
///
/// The item being looked at carries its timing in its zone
/// ([SpeciesItemTiming.run]), so the engine adds its own steps without
/// being handed it; work outside such a zone (the viewer) times nothing.
class SpeciesItemTiming {
  SpeciesItemTiming._(this._label, this._gapMs) {
    _last = _clock.elapsedMicroseconds;
    _start = _last;
  }

  static final _log = LoggerService.forClass(SpeciesItemTiming);
  static final _clock = Stopwatch()..start();
  static const _zoneKey = #speciesItemTiming;

  /// When the item before ended: the gap to the next one shows idle time
  /// between items, which no step accounts for.
  static int? _lastEnd;

  /// The timing of the item looked at in this zone, if any.
  static SpeciesItemTiming? get current =>
      Zone.current[_zoneKey] as SpeciesItemTiming?;

  /// Runs [body] for the item [label] with a timing in its zone, and logs
  /// it with what [outcome] says once [body] ended. Times nothing when the
  /// log would drop the line.
  static Future<T> run<T>(
    String label,
    Future<T> Function() body, {
    required String Function() outcome,
  }) async {
    if (!LoggerService.keeps(LogLevel.debug)) return body();
    final now = _clock.elapsedMicroseconds;
    final last = _lastEnd;
    final timing = SpeciesItemTiming._(
      label,
      last == null ? null : (now - last) ~/ 1000,
    );
    try {
      return await runZoned(body, zoneValues: {_zoneKey: timing});
    } finally {
      timing._finish(outcome());
    }
  }

  final String _label;
  final int? _gapMs;
  late final int _start;
  late int _last;
  final _steps = <String, int>{};

  /// Ends the step [name] here; a step taken twice adds up.
  void step(String name) {
    final now = _clock.elapsedMicroseconds;
    _steps[name] = (_steps[name] ?? 0) + (now - _last);
    _last = now;
  }

  void _finish(String outcome) {
    step('rest');
    final now = _clock.elapsedMicroseconds;
    _lastEnd = now;
    final steps = _steps.entries
        .map((e) => '${e.key}=${e.value ~/ 1000}')
        .join(' ');
    _log.debug(
      'timing $_label $outcome total=${(now - _start) ~/ 1000}ms '
      'gap=${_gapMs ?? '-'}ms $steps',
    );
  }
}
