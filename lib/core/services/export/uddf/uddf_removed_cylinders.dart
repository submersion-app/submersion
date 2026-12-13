import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_source_attribution.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';

/// A dive's record of the cylinders the diver removed (issue #5520), as a
/// full backup carries it: a `<removedcylinders>` element in the dive's
/// `informationafterdive`, beside `handsetfields`, holding the record's
/// JSON. Without it a restored dive had no record, and a re-parse paired a
/// removed computer cylinder onto the stage the diver added at its order.
///
/// A restore gives each source and computer a new id, so the record names
/// them as the other per-source blocks do (see [UddfSourceAttribution]):
/// `reconciled` lists the `ordinal` of each accounted `<source>` of the
/// dive, and each removed cylinder's `computer` is the ordinal of a source
/// that computer recorded.
abstract final class UddfRemovedCylinders {
  static const element = 'removedcylinders';

  /// Writes [stored], the dive's `removed_cylinders` value, for a dive with
  /// [sources]. A source or a removed cylinder's computer that no source
  /// names is left out: a computer no source recorded never re-parses this
  /// dive, and written without one the cylinder would match every computer.
  /// Writes nothing when no record is left.
  static void write(
    XmlBuilder builder,
    String? stored,
    List<DiveSourceExport> sources,
  ) {
    if (stored == null || stored.isEmpty) return;
    final record = RemovedCylinders.decode(stored);
    final reconciled = <int>{
      for (final key in record.reconciled)
        ?UddfSourceAttribution.sourceOrdinalOf(sources, key),
    }.toList()..sort();
    final removed = <Map<String, Object>>[
      for (final cylinder in record.removed) ?_entry(cylinder, sources),
    ];
    if (reconciled.isEmpty && removed.isEmpty) return;
    builder.element(
      element,
      nest: jsonEncode({'reconciled': reconciled, 'removed': removed}),
    );
  }

  static Map<String, Object>? _entry(
    RemovedCylinder cylinder,
    List<DiveSourceExport> sources,
  ) {
    final json = cylinder.toJson();
    if (cylinder.computerId == null) return json;
    final ordinal = UddfSourceAttribution.computerOrdinalOf(
      sources,
      cylinder.computerId,
    );
    if (ordinal == null) return null;
    return {...json, 'computer': ordinal};
  }

  /// The record [parent] (an `informationafterdive`) carries, as its decoded
  /// JSON object, or null for none or text that is not one.
  static Map<String, dynamic>? read(XmlElement parent) {
    final text = parent.findElements(element).firstOrNull?.innerText.trim();
    if (text == null || text.isEmpty) return null;
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// The stored `removed_cylinders` of those of [diveIds] that have one.
  /// Empty with no database open.
  static Future<Map<String, String>> load(List<String> diveIds) async {
    final db = DatabaseService.instance.databaseOrNull;
    if (db == null || diveIds.isEmpty) return const {};
    return loadFrom(db, diveIds);
  }

  static Future<Map<String, String>> loadFrom(
    AppDatabase db,
    List<String> diveIds,
  ) async {
    final rows =
        await (db.selectOnly(db.dives)
              ..addColumns([db.dives.id, db.dives.removedCylinders])
              ..where(
                db.dives.id.isIn(diveIds) &
                    db.dives.removedCylinders.isNotNull(),
              ))
            .get();
    return {
      for (final row in rows)
        row.read(db.dives.id)!: row.read(db.dives.removedCylinders)!,
    };
  }
}
