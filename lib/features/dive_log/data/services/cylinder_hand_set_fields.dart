import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';

/// A computer-written value of a cylinder that the diver can set by hand
/// (issue #5057), the cylinder counterpart of [HandSetField]. A re-parse
/// writes these from the fresh parse; once the diver has set one, it keeps
/// it unless the diver chooses the parse.
///
/// The name is the key stored in `dive_tanks.hand_set_fields`, so it never
/// changes. The gas mix spans the O2 and helium columns. The role spans the
/// role and its source: an unmarked role with no source can be the diver's
/// or an older importer's guess, and a re-parse replaces a guess (issue
/// #5801), so a role the diver sets is marked to keep it from that.
enum CylinderHandSetField {
  gasMix,
  startPressure,
  endPressure,
  volume,
  role;

  /// The field stored as [key], or null for a key a newer peer wrote.
  static CylinderHandSetField? fromKey(String key) {
    for (final field in values) {
      if (field.name == key) return field;
    }
    return null;
  }

  /// [row]'s value of this field, comparable with `==`: the gas mix is its
  /// (O2, helium) pair.
  Object? valueIn(DiveTank row) => switch (this) {
    gasMix => (row.o2Percent, row.hePercent),
    startPressure => row.startPressure,
    endPressure => row.endPressure,
    volume => row.volume,
    role => row.tankRole,
  };

  /// [companion] with this field's columns left as stored.
  DiveTanksCompanion leaveOut(DiveTanksCompanion companion) => switch (this) {
    gasMix => companion.copyWith(
      o2Percent: const Value.absent(),
      hePercent: const Value.absent(),
    ),
    startPressure => companion.copyWith(startPressure: const Value.absent()),
    endPressure => companion.copyWith(endPressure: const Value.absent()),
    volume => companion.copyWith(volume: const Value.absent()),
    role => companion.copyWith(
      tankRole: const Value.absent(),
      roleSource: const Value.absent(),
    ),
  };
}

/// Whether the diver set [row]'s role by hand (issue #5801), so no rule that
/// replaces an importer's guess applies to it.
bool roleSetByHand(DiveTank row) => HandSetMarks.decode(
  row.handSetFields,
).contains(CylinderHandSetField.role.name);

/// The known cylinder fields among [keys], stored as [HandSetMarks] writes
/// them.
Set<CylinderHandSetField> cylinderHandSetFieldsOf(Set<String> keys) => {
  for (final key in keys) ?CylinderHandSetField.fromKey(key),
};

/// A cylinder value the diver set by hand that a parse would have replaced.
class CylinderHandSetChange extends HandSetReviewChange {
  const CylinderHandSetChange({
    required this.tankId,
    required this.cylinderNumber,
    required this.field,
    required this.storedValue,
    required this.parsedValue,
    this.workingPressureBar,
  });

  /// The `dive_tanks` row.
  final String tankId;

  /// The cylinder's number as the dive page shows it, from 1.
  final int cylinderNumber;

  final CylinderHandSetField field;

  /// In [CylinderHandSetField.valueIn]'s shape.
  @override
  final Object? storedValue;

  @override
  final Object? parsedValue;

  /// The cylinder's rated pressure, which an imperial volume is read with.
  final double? workingPressureBar;
}

/// Whether the diver has set any cylinder value of [diveId] by hand. A
/// preview asks first, so a dive with none is never parsed twice.
Future<bool> hasCylinderHandSetMarks(AppDatabase db, String diveId) async {
  final rows =
      await (db.selectOnly(db.diveTanks)
            ..addColumns([db.diveTanks.handSetFields])
            ..where(
              db.diveTanks.diveId.equals(diveId) &
                  db.diveTanks.handSetFields.isNotNull(),
            ))
          .get();
  return rows.any(
    (row) =>
        HandSetMarks.decode(row.read(db.diveTanks.handSetFields)).isNotEmpty,
  );
}

/// [parse], the cylinder row a re-parse would write over [stored], with
/// every value the diver set by hand left as stored, unless named in
/// [replace].
///
/// [replace] holds the changes the diver chose the parse for, as a preview
/// showed them. One is kept when either side has moved since: the stored
/// value (a sync, another edit), or the value [parse] would write (a parse
/// that no longer reads as the preview did, or a pass that does not write
/// this field). The diver chose the value they saw, never another. [kept]
/// lists each kept value the parse would have changed. A replaced value
/// loses its mark, written in the returned companion.
({DiveTanksCompanion companion, List<CylinderHandSetChange> kept})
keepCylinderHandSetFields(
  DiveTanksCompanion parse,
  DiveTank stored, {
  required int cylinderNumber,
  Iterable<CylinderHandSetChange> replace = const [],
}) {
  final keys = HandSetMarks.decode(stored.handSetFields);
  final marked = cylinderHandSetFieldsOf(keys);
  if (marked.isEmpty) return (companion: parse, kept: const []);
  final written = stored.copyWithCompanion(parse);
  final replacing = {
    for (final change in replace)
      if (change.tankId == stored.id &&
          marked.contains(change.field) &&
          change.field.valueIn(stored) == change.storedValue &&
          change.field.valueIn(written) == change.parsedValue)
        change.field,
  };
  final keeping = marked.difference(replacing);
  final kept = [
    for (final field in CylinderHandSetField.values)
      if (keeping.contains(field) &&
          field.valueIn(stored) != field.valueIn(written))
        CylinderHandSetChange(
          tankId: stored.id,
          cylinderNumber: cylinderNumber,
          field: field,
          storedValue: field.valueIn(stored),
          parsedValue: field.valueIn(written),
          workingPressureBar: stored.workingPressure,
        ),
  ];
  final left = keeping.fold(parse, (c, field) => field.leaveOut(c));
  if (replacing.isEmpty) {
    return (companion: left, kept: List.unmodifiable(kept));
  }
  final remaining = keys.difference({
    for (final field in replacing) field.name,
  });
  return (
    companion: left.copyWith(
      handSetFields: Value(HandSetMarks.encode(remaining)),
    ),
    kept: List.unmodifiable(kept),
  );
}

/// [own]'s marks as stored after an exchange that gives it [other]'s start
/// and end pressures (issue #5057): the pressure marks come from [other],
/// with the values they marked, and every other mark, a newer peer's key
/// included, stays. Written in the exchange's own row write, so the row
/// clock that write stamps covers it.
String? exchangedPressureMarks(DiveTank own, DiveTank other) {
  final pressures = {
    CylinderHandSetField.startPressure.name,
    CylinderHandSetField.endPressure.name,
  };
  return HandSetMarks.encode({
    ...HandSetMarks.decode(own.handSetFields).difference(pressures),
    ...HandSetMarks.decode(other.handSetFields).intersection(pressures),
  });
}

/// Marks the cylinder values the diver changed by hand: [before] are the
/// dive's cylinder rows as they were before the dive page's Save wrote, and
/// the rows with the same ids now are compared with them. A cylinder the
/// Save added or removed has nothing to compare. Marks only grow here. Call
/// it inside the Save's transaction, so the mark reverts with it.
/// [issueRowClock] stamps each marked row, so a peer's older copy cannot
/// take the mark back.
Future<void> markCylinderHandSetChanges(
  AppDatabase db,
  Iterable<DiveTank> before, {
  required Future<String> Function() issueRowClock,
}) async {
  final byId = {for (final row in before) row.id: row};
  if (byId.isEmpty) return;
  final after = await (db.select(
    db.diveTanks,
  )..where((t) => t.id.isIn(byId.keys))).get();
  for (final row in after) {
    final previous = byId[row.id]!;
    final changed = {
      for (final field in CylinderHandSetField.values)
        if (field.valueIn(previous) != field.valueIn(row)) field.name,
    };
    if (changed.isEmpty) continue;
    final keys = HandSetMarks.decode(row.handSetFields);
    final marked = keys.union(changed);
    if (marked.length == keys.length) continue;
    await (db.update(db.diveTanks)..where((t) => t.id.equals(row.id))).write(
      DiveTanksCompanion(
        handSetFields: Value(HandSetMarks.encode(marked)),
        hlc: Value(await issueRowClock()),
      ),
    );
  }
}

/// Sets the marks of each cylinder a merge, split or uncombine has just
/// written, keyed by its id in [sourcesByTarget], from the cylinders it was
/// written from, as they were before the operation (issue #5057).
///
/// A mark follows the value it marked, as [carryHandSetMarks] does for the
/// dive: a field is marked on the target when its value there equals that
/// of a source that had it marked, so a value carried across stays the
/// diver's and one the operation recomputed (an uncombined half's span of a
/// shared cylinder, the end a fold took from the last half) does not. A key
/// this version does not know is carried as it is. The target's own marks
/// are replaced. [issueRowClock] stamps each row written, so a peer's older
/// copy cannot put a mark back. Call it inside the operation's transaction.
Future<void> carryCylinderHandSetMarks(
  AppDatabase db,
  Map<String, List<DiveTank>> sourcesByTarget, {
  required Future<String> Function() issueRowClock,
}) async {
  if (sourcesByTarget.isEmpty) return;
  final targets = await (db.select(
    db.diveTanks,
  )..where((t) => t.id.isIn(sourcesByTarget.keys))).get();
  for (final target in targets) {
    bool carries(String key, DiveTank source) =>
        switch (CylinderHandSetField.fromKey(key)) {
          null => true,
          final field => field.valueIn(source) == field.valueIn(target),
        };
    final carried = HandSetMarks.encode({
      for (final source in sourcesByTarget[target.id]!)
        for (final key in HandSetMarks.decode(source.handSetFields))
          if (carries(key, source)) key,
    });
    if (carried == target.handSetFields) continue;
    await (db.update(db.diveTanks)..where((t) => t.id.equals(target.id))).write(
      DiveTanksCompanion(
        handSetFields: Value(carried),
        hlc: Value(await issueRowClock()),
      ),
    );
  }
}

/// Clears, on each cylinder keyed in [fieldsByTank], the marks of its
/// fields, after a write that replaced their values with ones the diver did
/// not set (a download filling a planned dive), as [clearHandSetMarks] does
/// for the dive. Other marks, a newer peer's included, stay. [issueRowClock]
/// stamps each row written. Call it inside that write's transaction.
Future<void> clearCylinderHandSetMarks(
  AppDatabase db,
  Map<String, Set<CylinderHandSetField>> fieldsByTank, {
  required Future<String> Function() issueRowClock,
}) async {
  final named = {
    for (final MapEntry(key: id, value: fields) in fieldsByTank.entries)
      if (fields.isNotEmpty) id: fields,
  };
  if (named.isEmpty) return;
  final rows = await (db.select(
    db.diveTanks,
  )..where((t) => t.id.isIn(named.keys))).get();
  for (final row in rows) {
    final keys = HandSetMarks.decode(row.handSetFields);
    final remaining = keys.difference({
      for (final field in named[row.id]!) field.name,
    });
    if (remaining.length == keys.length) continue;
    await (db.update(db.diveTanks)..where((t) => t.id.equals(row.id))).write(
      DiveTanksCompanion(
        handSetFields: Value(HandSetMarks.encode(remaining)),
        hlc: Value(await issueRowClock()),
      ),
    );
  }
}
