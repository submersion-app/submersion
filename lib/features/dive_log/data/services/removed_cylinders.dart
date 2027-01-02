import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';

/// The key a parsed tank carries when imports before issue #6188 left its
/// cylinder out. A dive that lacks it lost it to the import, not to the
/// diver, so a resync adds it rather than recording it as removed.
const droppedByOlderImportsKey = 'droppedByOlderImports';

/// A cylinder the diver removed from a dive (issue #5520): what told it
/// apart from the dive's other cylinders, kept so a resync or re-parse that
/// still reads it from the file or computer does not add it back.
///
/// `dive_tanks` keeps no row for a removed cylinder and `deletion_log` names
/// only its id, so without this record a removed cylinder and one the file
/// gained look the same.
class RemovedCylinder {
  const RemovedCylinder({
    required this.tankOrder,
    this.sourceTankIndex,
    this.computerId,
    this.transmitterSerial,
    this.startPressure,
    this.o2Percent = 21.0,
    this.hePercent = 0.0,
  });

  /// The removed row's identity, as it stood when the diver removed it.
  factory RemovedCylinder.fromRow(DiveTank row) => RemovedCylinder(
    tankOrder: row.tankOrder,
    sourceTankIndex: row.sourceTankIndex,
    computerId: row.computerId,
    transmitterSerial: row.transmitterSerial,
    startPressure: row.startPressure,
    o2Percent: row.o2Percent,
    hePercent: row.hePercent,
  );

  /// Null for an entry that does not hold an order (written by a newer
  /// peer in a shape this version does not read).
  static RemovedCylinder? fromJson(Object? json) {
    if (json is! Map) return null;
    final order = json['order'];
    if (order is! int) return null;
    double? asDouble(Object? v) => v is num ? v.toDouble() : null;
    return RemovedCylinder(
      tankOrder: order,
      sourceTankIndex: json['index'] is int ? json['index'] as int : null,
      computerId: json['computer'] is String
          ? json['computer'] as String
          : null,
      transmitterSerial: json['serial'] is String
          ? json['serial'] as String
          : null,
      startPressure: asDouble(json['start']),
      o2Percent: asDouble(json['o2']) ?? 21.0,
      hePercent: asDouble(json['he']) ?? 0.0,
    );
  }

  final int tankOrder;
  final int? sourceTankIndex;
  final String? computerId;
  final String? transmitterSerial;
  final double? startPressure;
  final double o2Percent;
  final double hePercent;

  Map<String, Object> toJson() => {
    'order': tankOrder,
    'index': ?sourceTankIndex,
    'computer': ?computerId,
    'serial': ?transmitterSerial,
    'start': ?startPressure,
    'o2': o2Percent,
    'he': hePercent,
  };

  /// This cylinder as [computerId]'s, for a computer record merged into
  /// another.
  RemovedCylinder withComputer(String computerId) => RemovedCylinder(
    tankOrder: tankOrder,
    sourceTankIndex: sourceTankIndex,
    computerId: computerId,
    transmitterSerial: transmitterSerial,
    startPressure: startPressure,
    o2Percent: o2Percent,
    hePercent: hePercent,
  );

  /// This cylinder as a stored row of [diveId], so the pairing a resync
  /// runs on the dive's cylinders can run on removed ones too. [id] marks
  /// it as no real row.
  DiveTank asRow({required String id, required String diveId}) => DiveTank(
    id: id,
    diveId: diveId,
    o2Percent: o2Percent,
    hePercent: hePercent,
    tankOrder: tankOrder,
    tankRole: TankRole.backGas.name,
    startPressure: startPressure,
    transmitterSerial: transmitterSerial,
    sourceTankIndex: sourceTankIndex,
    computerId: computerId,
  );

  /// Whether this is the cylinder a re-parse of [computerId] reads at
  /// [index]: the computer's own cylinder, by the index it wrote, else by
  /// order for a row from before source indexes (the pre-v200 rule).
  bool isParsedTank({required String? computerId, required int index}) =>
      (this.computerId == null || this.computerId == computerId) &&
      (sourceTankIndex ?? tankOrder) == index;
}

/// What `dives.removed_cylinders` holds: the cylinders the diver removed,
/// and the sources whose cylinders a resync or re-parse has accounted for.
///
/// A source not yet accounted for is one the dive has not been checked
/// against since this record arrived. Its cylinders the diver removed before
/// then left no trace, so every one of its cylinders no stored row pairs
/// with is taken for one the diver removed, and recorded. From then on a
/// cylinder nothing pairs with is one the file or computer gained.
class RemovedCylinders {
  const RemovedCylinders({this.reconciled = const {}, this.removed = const []});

  /// The column's value, read leniently: null or a value this version
  /// cannot read is an empty record.
  factory RemovedCylinders.decode(String? json) {
    if (json == null || json.isEmpty) return const RemovedCylinders();
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return const RemovedCylinders();
      final reconciled = decoded['reconciled'];
      final removed = decoded['removed'];
      return RemovedCylinders(
        reconciled: {
          if (reconciled is List)
            for (final key in reconciled)
              if (key is String) key,
        },
        removed: [
          if (removed is List)
            for (final entry in removed) ?RemovedCylinder.fromJson(entry),
        ],
      );
    } on FormatException {
      return const RemovedCylinders();
    }
  }

  /// The keys of the sources accounted for (see [sourceKey]).
  final Set<String> reconciled;
  final List<RemovedCylinder> removed;

  /// The key a source is recorded under: its `dive_data_sources` id, or the
  /// empty string for a dive with no source row.
  static String sourceKey(String? sourceId) => sourceId ?? '';

  bool isReconciled(String? sourceId) =>
      reconciled.contains(sourceKey(sourceId));

  /// This record with [more] added, each cylinder once: removing the same
  /// cylinder again, as a repeated bulk replace does, adds nothing.
  RemovedCylinders withRemoved(Iterable<RemovedCylinder> more) {
    final seen = {for (final c in removed) jsonEncode(c.toJson())};
    return RemovedCylinders(
      reconciled: reconciled,
      removed: [
        ...removed,
        for (final c in more)
          if (seen.add(jsonEncode(c.toJson()))) c,
      ],
    );
  }

  /// This record with the cylinders of the computers [fromIds] as [toId]'s.
  RemovedCylinders withComputer(Set<String> fromIds, String toId) =>
      RemovedCylinders(reconciled: reconciled).withRemoved([
        for (final c in removed)
          fromIds.contains(c.computerId) ? c.withComputer(toId) : c,
      ]);

  RemovedCylinders reconciledFor(String? sourceId) => RemovedCylinders(
    reconciled: {...reconciled, sourceKey(sourceId)},
    removed: removed,
  );

  /// Two copies of the column merged: every cylinder either removed and
  /// every source either accounted for. Sync merges the column this way
  /// whichever copy of the dive wins, so a removal recorded on one device
  /// survives an edit made on another. Null only when both are.
  static String? union(String? a, String? b) {
    if (a == null || a.isEmpty) return b;
    if (b == null || b.isEmpty || a == b) return a;
    final left = RemovedCylinders.decode(a);
    final right = RemovedCylinders.decode(b);
    return RemovedCylinders(
      reconciled: {...left.reconciled, ...right.reconciled},
      removed: left.removed,
    ).withRemoved(right.removed).encode();
  }

  String encode() => jsonEncode({
    'reconciled': [...reconciled]..sort(),
    'removed': [for (final c in removed) c.toJson()],
  });

  /// [diveId]'s record.
  static Future<RemovedCylinders> read(AppDatabase db, String diveId) async {
    final row =
        await (db.selectOnly(db.dives)
              ..addColumns([db.dives.removedCylinders])
              ..where(db.dives.id.equals(diveId)))
            .getSingleOrNull();
    return RemovedCylinders.decode(row?.read(db.dives.removedCylinders));
  }

  /// Writes this as [diveId]'s record and marks the dive for sync.
  Future<void> write(
    AppDatabase db,
    SyncRepository sync, {
    required String diveId,
    required int now,
  }) async {
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(removedCylinders: Value(encode()), updatedAt: Value(now)),
    );
    await sync.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
  }
}

/// Records [diveId]'s cylinders as accounted for against [sourceId] (issue
/// #5520): an import or download that has just written every cylinder its
/// source reads, so no cylinder of that source can have been removed before
/// the record existed, and a resync or re-parse adds one the source gains.
Future<void> recordSourceAccounted(
  AppDatabase db,
  SyncRepository sync, {
  required String diveId,
  required String sourceId,
  required int now,
}) => db.transaction(() async {
  final record = await RemovedCylinders.read(db, diveId);
  if (record.isReconciled(sourceId)) return;
  await record
      .reconciledFor(sourceId)
      .write(db, sync, diveId: diveId, now: now);
});

/// Records [rows], cylinders about to be removed from [diveId], as removed
/// (issue #5520). A dive with no data source and no record yet records
/// nothing: it has no file or computer to read them back from.
Future<void> recordRemovedCylinders(
  AppDatabase db,
  SyncRepository sync, {
  required String diveId,
  required Iterable<DiveTank> rows,
  required int now,
}) async {
  if (rows.isEmpty) return;
  // Read, merge and write in one transaction, so two removals that overlap
  // cannot both read the same record and drop each other's cylinder.
  await db.transaction(() async {
    final record = await RemovedCylinders.read(db, diveId);
    if (record.reconciled.isEmpty && record.removed.isEmpty) {
      final source = await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.equals(diveId))).get();
      if (source.isEmpty) return;
    }
    await record
        .withRemoved(rows.map(RemovedCylinder.fromRow))
        .write(db, sync, diveId: diveId, now: now);
  });
}
