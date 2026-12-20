/// Where a dive center's stamp lands in a dive's Official Stamp box, as a
/// shift in PDF points from the centre (issue #6013).
///
/// A stamp pressed by hand never lands dead centre, so a printed stamp that
/// sits perfectly in the middle of every box looks machine-made. Each dive
/// gets a small shift of its own. It is derived from the dive's id rather
/// than drawn at random, so exporting the same logbook twice gives the same
/// pages.
class StampPlacement {
  const StampPlacement(this.dx, this.dy);

  /// The furthest a stamp moves from the centre, in each direction, in PDF
  /// points (about 2 mm). Enough to read as hand-pressed in a 100 pt box,
  /// small enough that the stamp at most just touches the border.
  static const double maxShift = 6;

  /// No shift at all.
  static const centred = StampPlacement(0, 0);

  /// The shift for the dive with [diveId]: the same for that dive on every
  /// export, and spread evenly over the range across dives.
  factory StampPlacement.forDive(String diveId) {
    final hash = _fnv1a(diveId);
    return StampPlacement(_spread(hash & 0xFFFF), _spread(hash >>> 16));
  }

  /// Horizontal shift in PDF points; positive moves right.
  final double dx;

  /// Vertical shift in PDF points; positive moves down.
  final double dy;

  /// Maps 16 bits evenly onto -[maxShift]..[maxShift].
  static double _spread(int bits) => (bits / 0xFFFF * 2 - 1) * maxShift;

  /// 32-bit FNV-1a over the UTF-16 code units of [text]. A fixed hash, unlike
  /// `String.hashCode`, which Dart does not promise to keep across runs.
  static int _fnv1a(String text) {
    var hash = 0x811C9DC5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    // Fold the high half in, so ids that differ only in their last
    // characters still move both coordinates.
    return hash ^ (hash >>> 16) * 0x45D9F3B & 0xFFFFFFFF;
  }
}
