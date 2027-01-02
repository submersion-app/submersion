import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';

/// The deco settings a source gives as one set (issue #1798).
const _decoSettings = {
  HandSetField.decoAlgorithm,
  HandSetField.gradientFactorLow,
  HandSetField.gradientFactorHigh,
  HandSetField.decoConservatism,
};

/// Takes out of a primary source switch the values the diver set by hand
/// (issue #6318): the ones marked so, and [corrected], the ones found to be
/// theirs from before marks existed.
class PrimarySwitchKeeper {
  PrimarySwitchKeeper(
    Dive stored, {
    required Set<HandSetField> corrected,
    required this.keepsSurfaceInterval,
  }) : marked = corrected.fold(stored, withHandSetMark);

  /// The dive as read before the switch, with a mark on each value the
  /// diver set. The switch carries the marks of what it leaves, so a value
  /// kept once is known to be the diver's the next time.
  final Dive marked;

  /// Whether the surface interval is the diver's. It has no mark of its own.
  final bool keepsSurfaceInterval;

  /// [written] without the diver's values, and the rest fitted to them: the
  /// exit follows a kept start or runtime, the bottom time never exceeds a
  /// kept runtime, and one kept deco setting keeps the whole set, so the
  /// dive never holds a pair of gradient factors nobody used.
  DivesCompanion apply(DivesCompanion written) {
    final fields = HandSetMarks.fieldsOf(
      HandSetMarks.decode(marked.handSetFields),
    );
    var kept = keepHandSetFields(written, marked).companion;
    if (fields.any(_decoSettings.contains)) {
      kept = _decoSettings.fold(kept, (c, field) => field.leaveOut(c));
    }
    if (keepsSurfaceInterval) {
      kept = kept.copyWith(surfaceIntervalSeconds: const Value.absent());
    }
    final runtime = kept.runtime.present ? kept.runtime.value : marked.runtime;
    final bottomTime = kept.bottomTime.present ? kept.bottomTime.value : null;
    return bottomTime != null && runtime != null && bottomTime > runtime
        ? kept.copyWith(bottomTime: Value(runtime))
        : kept;
  }
}
