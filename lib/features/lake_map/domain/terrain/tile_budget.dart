import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:submersion/core/platform/host_platform.dart';

/// Why the budget last stayed or moved, for a debug overlay.
enum TileBudgetReason { start, memory, slow, headroom, hold }

/// Live-tile budget that finds its own level on each device: it grows in
/// small steps while frames are fast, the budget is actually used and memory
/// is free, and shrinks at once on slow frames or memory pressure. The cap
/// comes from the device's memory, so a 4 GB phone ends up lower than a 12 GB
/// one without a table of models.
class TileBudget {
  TileBudget({
    required int start,
    required this.min,
    required this.max,
    this.memoryCeilingBytes,
    this.step = 50,
  }) : value = start.clamp(min, max),
       _cap = max;

  /// Budget for [memoryCeilingBytes] on this platform: a quarter of the
  /// physical memory on Android (read from /proc/meminfo), none elsewhere.
  /// iOS brakes on the memory it still allows instead (see [frame]).
  static int? deviceCeiling() {
    if (kIsWeb || !HostPlatform.isAndroid) return null;
    try {
      final line = File(
        '/proc/meminfo',
      ).readAsLinesSync().firstWhere((l) => l.startsWith('MemTotal:'));
      final kb = int.parse(line.split(RegExp(r'\s+'))[1]);
      return kb * 1024 ~/ 4;
    } on Object {
      return null; // unreadable: fall back to frame time only
    }
  }

  int value;
  final int min;
  final int max;
  final int step;

  /// Where growth ends: [max], or less after a [memoryWarning].
  int _cap;

  /// Resident memory the app may reach; null = no memory limit.
  final int? memoryCeilingBytes;

  /// Below this much memory left before the system ends the app (iOS's
  /// `os_proc_available_memory`, see [frame]), the budget shrinks; growing
  /// needs twice as much. A step adds at most a tenth of [max] tiles,
  /// around 100 MB at the cap, so the margin holds a step and the app.
  static const int lowAvailableBytes = 384 * 1024 * 1024;

  double _windowMs = 0;
  int _frames = 0;
  double _sumMs = 0;
  double _worstMs = 0;

  /// The display's refresh period (8.3 ms at 120 Hz, 16.7 ms at 60 Hz); the
  /// thresholds are relative to it, since fixed values would never let a
  /// 60 Hz phone grow. Taken from the platform, not estimated from frame
  /// times: phone frames arrive unevenly (some 4 ms apart), and the shortest
  /// one passed for a 250 Hz display, which held the budget at its minimum.
  double vsyncMs = 1000 / 60;

  /// Refresh period for a reported [refreshRate] (Hz), within 60 to 144 Hz;
  /// 60 Hz when the platform reports nothing usable.
  static double periodFor(double refreshRate) {
    if (!refreshRate.isFinite || refreshRate <= 0) return 1000 / 60;
    return 1000 / refreshRate.clamp(60.0, 144.0);
  }

  /// What the last decision was.
  TileBudgetReason reason = TileBudgetReason.start;

  /// Whether a second of frames was judged yet. Until then [value] is only
  /// the level the budget started at, and a view that stops drawing keeps it.
  bool get judged => _judged;
  bool _judged = false;

  /// The level that proved too high for a camera standing still: growing to
  /// it made frames slow or memory short. Growth stays below it until the
  /// camera moves, since the same view costs the same again. Without it a
  /// display that shows a late frame one refresh later (16.7 ms or 33.3 ms,
  /// nothing between) grew and shrank for ever, and the view never came to
  /// rest.
  int? _tooHigh;

  /// Whether the last change was growth: a shrink after it is about the
  /// level grown to, not about a view that was still loading.
  bool _grew = false;

  /// Windows ignored after start: the first load makes frames slow, and
  /// judging them shrank a desktop budget before anything was on screen.
  int _warmup = 2;

  /// Windows a memory shrink is given to show in the resident size: freed
  /// tiles rarely lower it at once (the Dart heap and malloc keep pages),
  /// and shrinking every second while it lagged took the budget to its
  /// minimum in five seconds.
  static const memorySettleWindows = 3;

  int _memorySettle = 0;
  int _rssAtShrink = 0;

  /// Growth past the resident size at a memory shrink, as a fraction of it,
  /// that ends the settle early: ordinary allocation moves the resident
  /// size a little either way, and ending on any rise shrank every second.
  static const memoryGrowthMargin = 0.02;

  /// A frame this long is a pause (another page or app was in front and the
  /// ticker stood still), not a slow frame.
  static const double pauseMs = 1000;

  /// The system is short of memory and may end the app: shrinks at once and
  /// never grows past that again. Where no ceiling is known (iOS) this is
  /// the only limit memory sets. Returns true when the budget changed.
  bool memoryWarning() {
    final before = value;
    value = _cap = math.max(min, (value * 0.7).round());
    _grew = false;
    reason = TileBudgetReason.memory;
    return value != before;
  }

  /// Records one frame; evaluates once a second and returns true when the
  /// budget changed. [limiting]: the terrain had to coarsen its detail to
  /// stay within the budget, so more tiles would show more. (A gate on "no
  /// tiles pending" never opened while moving.) [availableBytes]: memory the
  /// system still lets the app use before it ends it, where the platform
  /// tells (iOS, which has no [memoryCeilingBytes] and keeps frames fast
  /// until it ends the app); null where unknown. [moved]: the camera moved
  /// since the frame before, so a level that was too high may fit now.
  bool frame(
    double ms, {
    required int rssBytes,
    required bool limiting,
    required bool moved,
    int? availableBytes,
  }) {
    if (moved) _tooHigh = null;
    if (ms >= pauseMs) return false;
    _frames++;
    _sumMs += ms;
    _worstMs = math.max(_worstMs, ms);
    _windowMs += ms;
    if (_windowMs < 1000) return false;
    final avg = _sumMs / _frames;
    final worst = _worstMs;
    _windowMs = 0;
    _frames = 0;
    _sumMs = 0;
    _worstMs = 0;
    if (_warmup > 0) {
      _warmup--;
      reason = TileBudgetReason.start;
      return false;
    }
    return _decide(avg, worst, rssBytes, limiting, availableBytes);
  }

  bool _decide(
    double avg,
    double worst,
    int rss,
    bool limiting,
    int? available,
  ) {
    _judged = true;
    final before = value;
    final ceiling = memoryCeilingBytes;
    // Over the ceiling, or little left before iOS ends the app.
    final short =
        (ceiling != null && rss > ceiling) ||
        (available != null && available < lowAvailableBytes);
    if (!short) _memorySettle = 0;
    // Still settling after a memory shrink: shrink again only if the
    // resident size kept growing clearly past where it was then.
    final settling =
        _memorySettle > 0 && rss <= _rssAtShrink * (1 + memoryGrowthMargin);
    if (_memorySettle > 0) _memorySettle--;
    // Grow by a tenth (at least [step]): from 500 to the cap in about half
    // the time of fixed 50-tile steps.
    final int next = math.min(_cap, value + math.max(step, value ~/ 10));
    if (short && !settling) {
      _shrinkFrom(before);
      value = math.max(min, (value * 0.85).round());
      reason = TileBudgetReason.memory;
      _memorySettle = memorySettleWindows;
      _rssAtShrink = rss;
    } else if (avg > math.max(vsyncMs * 1.6, 20)) {
      // Slow means under 50 fps (or 1.6 periods on a 60 Hz display): a map
      // needs no 144 fps, and a 144 Hz desktop shrank at 78 fps.
      _shrinkFrom(before);
      value = math.max(min, (value * 0.85).round());
      reason = TileBudgetReason.slow;
    } else if (avg < vsyncMs * 1.15 &&
        worst < vsyncMs * 3 &&
        limiting &&
        next < (_tooHigh ?? next + 1) &&
        (ceiling == null || rss < ceiling * 0.85) &&
        (available == null || available > lowAvailableBytes * 2)) {
      value = next;
      _grew = value != before;
      reason = TileBudgetReason.headroom;
    } else {
      reason = TileBudgetReason.hold;
    }
    return value != before;
  }

  /// Remembers [level] as too high when growing to it brought the shrink.
  void _shrinkFrom(int level) {
    if (_grew) _tooHigh = level;
    _grew = false;
  }
}
