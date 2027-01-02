import 'dart:math' as math;

/// Where one animal of the sea is, and how it lies in the water.
///
/// [across] and [down] are shares of the space it swims in. [facing] goes from
/// 1 (to the right) through 0 (turning) to -1 (to the left), and [tilt] is in
/// radians, nose down when positive while it swims to the right.
typedef SwimPose = ({double across, double down, double facing, double tilt});

/// The pose at [time], in ocean cycles of ten seconds, of the animal numbered
/// [index] that starts at [start] of the way across. [seed], from 0 to 1,
/// makes it unlike the others. A [slow] one is a turtle among fish.
///
/// Most cross the water, half of them each way, each at a pace of its own that
/// swells and ebbs as it beats its tail and glides. Every fourth keeps to its
/// place and swims to and fro.
SwimPose swimPose({
  required int index,
  required double time,
  required double start,
  required double seed,
  bool slow = false,
}) {
  double vary(double by) => (seed * by) % 1.0;
  const turn = 2 * math.pi;

  final wander = time * (slow ? 0.6 : 1.1 + vary(17)) + seed;
  final down =
      0.2 +
      0.6 * vary(5) +
      0.07 * math.sin(wander * turn) +
      0.04 * math.sin(wander * 1.7 * turn + index);
  final sinking = math.cos(wander * turn);

  if (index % 4 == 3 && !slow) {
    final round = (time * (0.7 + 0.5 * vary(13)) + seed) * turn;
    final facing = (math.cos(round) * 5).clamp(-1.0, 1.0).toDouble();
    return (
      across: start + (0.06 + 0.07 * vary(19)) * math.sin(round),
      down: down,
      facing: facing,
      tilt: 0.16 * sinking * facing,
    );
  }

  final direction = index % 4 == 1 || index == 10 ? -1.0 : 1.0;
  final pace = slow ? 0.08 + 0.05 * vary(11) : 0.18 + 0.42 * vary(11);
  final beat = slow ? 1.5 : 1.8 + 1.4 * vary(23);
  // Never backwards: the swell takes at most four fifths of the pace.
  final way =
      time * pace +
      0.8 * pace / (beat * turn) * math.sin((time * beat + seed) * turn);
  return (
    across: (start + direction * way) % 1.0,
    down: down,
    facing: direction,
    tilt: 0.16 * sinking * direction,
  );
}

/// Where a jellyfish hangs, as [SwimPose] counts it, how far its bell is drawn
/// together, from 0 to 1, and how its tentacles sway, from -1 to 1.
typedef JellyfishPose = ({
  double across,
  double down,
  double tilt,
  double squeeze,
  double sway,
});

/// The pose at [time] of the jellyfish that hangs about [start]. It drifts
/// rather than swims: each beat of its bell lifts it, and it sinks until the
/// next.
JellyfishPose jellyfishPose({
  required double time,
  required double start,
  required double seed,
}) {
  const turn = 2 * math.pi;
  final beat = (time * (2.6 + 0.8 * seed) + seed) % 1.0;
  // Drawn together quickly, spread again slowly.
  final squeeze = beat < 0.25
      ? math.sin(beat / 0.25 * math.pi / 2)
      : (1 + math.cos((beat - 0.25) / 0.75 * math.pi)) / 2;
  final drift = (time * 0.17 + seed) * turn;
  return (
    across: start + 0.035 * math.sin(drift),
    down:
        0.45 +
        0.16 * math.sin(time * (0.33 + 0.1 * seed) * turn + seed * 9) -
        0.07 * squeeze,
    tilt: 0.14 * math.cos(drift),
    squeeze: squeeze,
    sway: math.sin((time * 1.3 + seed) * turn),
  );
}
