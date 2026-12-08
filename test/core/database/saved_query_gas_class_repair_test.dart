import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/change_log/change_log_rewrites.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/saved_query_gas_class_repair.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';

/// The Refine sheet's old gas chips saved an O2 range on any cylinder; they
/// now save the dive's gas class (issue #5510), and saved searches made with
/// the old chips are rewritten to it.
void main() {
  ConditionNode o2(QueryOp op, double v) =>
      ConditionNode(FieldPath(['o2']), op, NumberValue(v, null));
  ScopedNode tanks(QueryNode inner) => ScopedNode(FieldPath(['tanks']), inner);
  ConditionNode gas(String name) =>
      ConditionNode(FieldPath(['gas']), QueryOp.eq, EnumValue(name));

  final airChip = tanks(AndNode([o2(QueryOp.gte, 20), o2(QueryOp.lte, 22)]));
  final nitroxChip = tanks(o2(QueryOp.gte, 22));
  final trimixChip = tanks(o2(QueryOp.lte, 21));
  final favourite = ConditionNode(
    FieldPath(['favorite']),
    QueryOp.eq,
    const BoolValue(true),
  );

  group('rewriteLegacyGasChipRanges', () {
    test('each chip shape becomes its class', () {
      expect(rewriteLegacyGasChipRanges(airChip), gas('air'));
      expect(rewriteLegacyGasChipRanges(nitroxChip), gas('nitrox'));
      expect(rewriteLegacyGasChipRanges(trimixChip), gas('trimix'));
    });

    test('the air bounds match in either order', () {
      expect(
        rewriteLegacyGasChipRanges(
          tanks(AndNode([o2(QueryOp.lte, 22), o2(QueryOp.gte, 20)])),
        ),
        gas('air'),
      );
    });

    test('a one-child group inside the scope still matches', () {
      expect(
        rewriteLegacyGasChipRanges(tanks(AndNode([o2(QueryOp.gte, 22)]))),
        gas('nitrox'),
      );
    });

    test('a chip shape nested in a larger query is replaced in place', () {
      expect(
        rewriteLegacyGasChipRanges(AndNode([favourite, nitroxChip])),
        AndNode([favourite, gas('nitrox')]),
      );
      expect(
        rewriteLegacyGasChipRanges(OrNode([airChip, NotNode(trimixChip)])),
        OrNode([gas('air'), NotNode(gas('trimix'))]),
      );
    });

    test('other cylinder conditions are left alone', () {
      final unrelated = [
        tanks(o2(QueryOp.gte, 30)),
        tanks(
          AndNode([
            o2(QueryOp.gte, 22),
            ConditionNode(
              FieldPath(['role']),
              QueryOp.eq,
              const EnumValue('backGas'),
            ),
          ]),
        ),
        tanks(
          ConditionNode(
            FieldPath(['he']),
            QueryOp.gt,
            const NumberValue(0, null),
          ),
        ),
        favourite,
      ];
      for (final node in unrelated) {
        expect(identical(rewriteLegacyGasChipRanges(node), node), isTrue);
      }
    });
  });

  group('rewriteLegacyGasChipQueryJson', () {
    test("a chip query's JSON comes back as the class", () {
      final rewritten = rewriteLegacyGasChipQueryJson(
        jsonEncode(queryNodeToJson(nitroxChip)),
      );
      expect(
        queryNodeFromJson(
          (jsonDecode(rewritten! as String) as Map).cast<String, Object?>(),
        ),
        gas('nitrox'),
      );
    });

    test('anything it cannot read comes back as it was', () {
      const junk = '{not json';
      expect(identical(rewriteLegacyGasChipQueryJson(junk), junk), isTrue);
      expect(rewriteLegacyGasChipQueryJson(null), isNull);
      expect(rewriteLegacyGasChipQueryJson(7), 7);
      final other = jsonEncode(queryNodeToJson(favourite));
      expect(identical(rewriteLegacyGasChipQueryJson(other), other), isTrue);
    });

    // A query saved after v429 may hold the same shape on purpose, so only a
    // value logged before v429 is repaired, as the rung rewrote it; one
    // logged after reverts exactly. Nothing is refused, so a search deleted
    // before the update can still be restored (review of #5510).
    test('the change log repairs a query logged before v429 only', () {
      expect(changeLogRewrittenColumns['saved_queries.query_json'], 429);
      bool refused(int version) => changeLogValueRewritten(
        changeLogRewrittenColumns,
        'saved_queries',
        'query_json',
        version,
      );
      expect(refused(428), isFalse);
      expect(refused(429), isFalse);
      Object? now(Object? value, int version) => changeLogRepairedValue(
        changeLogRewrittenColumns,
        'saved_queries',
        'query_json',
        value,
        schemaVersion: version,
      );
      final chip = jsonEncode(queryNodeToJson(airChip));
      expect(now(chip, 428), jsonEncode(queryNodeToJson(gas('air'))));
      expect(now(chip, 429), chip);
      final other = jsonEncode(queryNodeToJson(favourite));
      expect(now(other, 428), other);
    });
  });

  test('the repair rewrites chip-made rows once and reports them', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    Future<void> saved(String id, QueryNode node, {String subject = 'dives'}) =>
        db
            .into(db.savedQueries)
            .insert(
              SavedQueriesCompanion.insert(
                id: id,
                subject: subject,
                name: id,
                queryJson: jsonEncode(queryNodeToJson(node)),
                createdAt: 1,
                updatedAt: 2,
                hlc: Value('hlc-$id'),
              ),
            );
    await saved('chip', AndNode([favourite, nitroxChip]));
    await saved('other', favourite);
    // The chips lived on the dive filter only (spec): another subject's
    // search is left as saved.
    final tripScope = ScopedNode(FieldPath(['dives']), nitroxChip);
    await saved('trip', tripScope, subject: 'trips');

    expect(await repairLegacyGasChipSavedQueries(db), 1);
    final rows = {
      for (final r in await db.select(db.savedQueries).get()) r.id: r,
    };
    expect(
      queryNodeFromJson(
        (jsonDecode(rows['chip']!.queryJson) as Map).cast<String, Object?>(),
      ),
      AndNode([favourite, gas('nitrox')]),
    );
    expect(rows['other']!.queryJson, jsonEncode(queryNodeToJson(favourite)));
    expect(rows['trip']!.queryJson, jsonEncode(queryNodeToJson(tripScope)));
    // A rewritten search is an edit the next sync publishes: its stamp is
    // cleared for backfillMissingHlc and its updated_at moves. The others
    // keep theirs.
    expect(rows['chip']!.hlc, isNull);
    expect(rows['chip']!.updatedAt, greaterThan(2));
    expect(rows['other']!.hlc, 'hlc-other');
    expect(rows['other']!.updatedAt, 2);
    expect(await repairLegacyGasChipSavedQueries(db), 0);
  });
}
