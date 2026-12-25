import 'dart:math' as math;

/// Where a dive center's stamp lands in a dive's Official Stamp box: a
/// shift in PDF points from the centre and a slight tilt (issue #6013).
///
/// A stamp pressed by hand never lands dead centre or perfectly straight, so
/// a printed stamp that sits square in the middle of every box looks
/// machine-made. Each dive gets a small shift and tilt of its own. It is
/// derived from the dive's id rather than drawn at random, so exporting the
/// same logbook twice gives the same pages.
class StampPlacement {
  const StampPlacement(this.dx, this.dy, [this.tilt = 0]);

  /// The furthest a stamp moves from the centre, in each direction, in PDF
  /// points (about 2 mm). Enough to read as hand-pressed in a 100 pt box;
  /// [sideWithin] sizes the stamp so that it still stays inside.
  static const double maxShift = 6;

  /// The furthest a stamp turns either way, in degrees.
  static const double maxTilt = 4;

  /// No shift and no tilt.
  static const centred = StampPlacement(0, 0);

  /// The shift for the dive with [diveId]: the same for that dive on every
  /// export, and spread evenly over the range across dives.
  factory StampPlacement.forDive(String diveId) {
    final hash = _fnv1a(diveId);
    // A second, salted hash for the tilt, so how far a stamp turns does not
    // follow where it moved.
    final tiltBits = _fnv1a('tilt:$diveId') & 0xFFFF;
    return StampPlacement(
      _spread(hash & 0xFFFF, maxShift),
      _spread(hash >>> 16, maxShift),
      _spread(tiltBits, maxTilt),
    );
  }

  /// The longer side of a stamp of [width] by [height], in any unit, that
  /// stays within a square of [room] points wherever it lands.
  ///
  /// It is measured at the furthest shift and tilt rather than at each dive's
  /// own, so a center's stamp is the same size on every dive.
  static double sideWithin(
    double room, {
    required double width,
    required double height,
  }) {
    const angle = maxTilt * math.pi / 180;
    final cos = math.cos(angle), sin = math.sin(angle);
    final across = width * cos + height * sin;
    final down = width * sin + height * cos;
    return (room - 2 * maxShift) *
        math.max(width, height) /
        math.max(across, down);
  }

  /// Horizontal shift in PDF points; positive moves right.
  final double dx;

  /// Vertical shift in PDF points; positive moves down.
  final double dy;

  /// Rotation in degrees; positive turns clockwise.
  final double tilt;

  /// Maps 16 bits evenly onto -[max]..[max].
  static double _spread(int bits, double max) => (bits / 0xFFFF * 2 - 1) * max;

  /// 32-bit FNV-1a over the UTF-16 code units of [text]. A fixed hash, unlike
  /// `String.hashCode`, which Dart does not promise to keep across runs.
  ///
  /// The multiply takes the hash's halves apart: in one go it reaches about
  /// 2^56, past the 2^53 up to which JavaScript holds integers exactly, and
  /// the web build would stamp a dive in another spot than a native one.
  static int _fnv1a(String text) {
    var hash = 0x811C9DC5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      final low = (hash & 0xFFFF) * 0x01000193;
      final high = ((hash >>> 16) * 0x01000193) & 0xFFFF;
      hash = (low + high * 0x10000) & 0xFFFFFFFF;
    }
    // Fold the high half in, so ids that differ only in their last
    // characters still move both coordinates.
    return hash ^ (hash >>> 16) * 0x45D9F3B & 0xFFFFFFFF;
  }
}
