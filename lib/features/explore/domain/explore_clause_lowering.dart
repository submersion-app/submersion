import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/syntax/date_grammar.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/equipment/query/service_due_within_query.dart';
import 'package:submersion/features/explore/domain/explore_compilation.dart';
import 'package:submersion/features/explore/domain/explore_fields.dart';
import 'package:submersion/features/explore/domain/query_model.dart';

typedef LoweredClause = ({
  List<QueryNode> nodes,
  ClauseChip? chip,
  String? error,
});

LoweredClause _fail(String error) =>
    (nodes: const [], chip: null, error: error);

/// One model clause as query nodes on its registry path (#2365 PR 5). The
/// model chose the words; units, bounds and values are decided here. [now]
/// anchors the date and days kinds.
LoweredClause lowerClause(
  QueryClause c,
  ExploreField? field,
  UnitPrefs units, {
  DateTime? now,
}) {
  if (field == null) return _fail('unknownField');
  if (!field.ops.contains(c.op)) return _fail('invalid');
  return switch (field.kind) {
    ExploreValueKind.number => _number(c, field, units),
    ExploreValueKind.flag => _flag(c, field),
    ExploreValueKind.enumName => _enum(c, field),
    ExploreValueKind.typeName => _typeName(c, field),
    ExploreValueKind.date => _date(c, field, now ?? DateTime.now()),
    ExploreValueKind.days => _days(c, field),
  };
}

/// A date field compared with a time phrase: lt is before the period and
/// lte up to its end, gt is after the period and gte from its start, and eq
/// is within it. A bare number is a year.
LoweredClause _date(QueryClause c, ExploreField field, DateTime now) {
  final text = switch (c.value) {
    final String s => s,
    final num n => '${n.toInt()}',
    _ => null,
  };
  if (text == null) return _fail('invalid');
  final range = parseDateText(text, now: now);
  if (range == null) return _fail('unknownTime');
  final key = field.path.last;
  ConditionNode at(QueryOp op, DateTime d) =>
      ConditionNode(FieldPath([key]), op, DateValue(d));
  final nodes = <QueryNode>[
    ...switch (c.op) {
      ClauseOp.lt => [if (range.start != null) at(QueryOp.lt, range.start!)],
      ClauseOp.lte => [if (range.end != null) at(QueryOp.lte, range.end!)],
      ClauseOp.gt => [if (range.end != null) at(QueryOp.gt, range.end!)],
      ClauseOp.gte => [if (range.start != null) at(QueryOp.gte, range.start!)],
      _ => [
        if (range.start != null) at(QueryOp.gte, range.start!),
        if (range.end != null) at(QueryOp.lte, range.end!),
      ],
    },
  ];
  if (nodes.isEmpty) return _fail('invalid');
  return (
    nodes: nodes,
    chip: ClauseChip(
      field: field,
      op: c.op,
      value: (start: range.start, end: range.end),
      dimension: FieldDimension.none,
    ),
    error: null,
  );
}

/// "Due within N days", inclusive: the equipment filter's Due within
/// condition (#1713), overdue gear or gear whose soonest dated service clock
/// is at most N whole days from now. The days are counted when the query
/// runs, so a saved result stays relative. The one days field is
/// `serviceDueWithin`.
LoweredClause _days(QueryClause c, ExploreField field) {
  final raw = c.value;
  if (raw is! num) return _fail('invalid');
  if (raw < 0 || raw > kServiceDueWithinMaxDays) return _fail('outOfRange');
  // "Fewer than 30 days" stops before the thirtieth, as a strict count does.
  final days = c.op == ClauseOp.lt ? raw.ceil() - 1 : raw.round();
  if (days < 0) return _fail('outOfRange');
  return (
    nodes: [serviceDueWithinNode(days)],
    chip: ClauseChip(
      field: field,
      op: ClauseOp.lte,
      value: days,
      dimension: FieldDimension.none,
    ),
    error: null,
  );
}

List<String> _strings(Object raw) =>
    raw is List ? raw.whereType<String>().toList() : [if (raw is String) raw];

LoweredClause _flag(QueryClause c, ExploreField field) {
  final v = c.value;
  if (v != true && v != false) return _fail('invalid');
  final on = v == true;
  final QueryNode? node = switch (field.name) {
    'favorite' when on => ConditionNode(
      FieldPath(['favorite']),
      QueryOp.eq,
      const BoolValue(true),
    ),
    'deco' => ConditionNode(FieldPath(['deco']), QueryOp.eq, BoolValue(on)),
    'noBuddy' when on => ConditionNode(
      FieldPath(['buddies']),
      QueryOp.isEmpty,
      null,
    ),
    'noRole' when on => ConditionNode(
      FieldPath(['role']),
      QueryOp.isEmpty,
      null,
    ),
    _ => null,
  };
  if (node == null) return _fail('invalid');
  return (
    nodes: [node],
    chip: ClauseChip(
      field: field,
      op: c.op,
      value: on,
      dimension: FieldDimension.none,
    ),
    error: null,
  );
}

LoweredClause _enum(QueryClause c, ExploreField field) {
  final values = _strings(c.value);
  if (values.isEmpty) return _fail('invalid');
  final allowed = field.enumValues!;
  if (values.any((v) => !allowed.contains(v))) return _fail('invalid');
  // The model's tokens (weekday: mon..sun) map onto the registry's names,
  // which run Monday first too.
  final tokens = field.tokens;
  final names = tokens == null
      ? values
      : [for (final v in values) field.field!.enumValues![tokens.indexOf(v)]];
  final QueryNode node = ConditionNode(
    FieldPath(field.path),
    QueryOp.inList,
    ListValue([for (final n in names) EnumValue(n)]),
  );
  // "Not" keeps the dives where the field was never recorded: the query
  // tree's NOT treats an unknown as not matching, where the complement of
  // the listed values would silently drop every blank dive.
  return (
    nodes: [c.op == ClauseOp.not ? NotNode(node) : node],
    chip: ClauseChip(
      field: field,
      op: c.op,
      value: values,
      dimension: FieldDimension.none,
    ),
    error: null,
  );
}

/// A dive type is the diver's own entity, named in their words: an exact
/// (case-insensitive) match on any of the names through the types junction.
LoweredClause _typeName(QueryClause c, ExploreField field) {
  final values = _strings(c.value);
  if (values.isEmpty) return _fail('invalid');
  return (
    nodes: [
      ConditionNode(
        FieldPath(field.path),
        QueryOp.inList,
        ListValue([for (final v in values) StringValue(v)]),
      ),
    ],
    chip: ClauseChip(
      field: field,
      op: c.op,
      value: values,
      dimension: FieldDimension.none,
    ),
    error: null,
  );
}

LoweredClause _number(QueryClause c, ExploreField field, UnitPrefs units) {
  if (!unitFits(field.dimension, c.unit)) return _fail('invalid');
  final rate = field.dimension == FieldDimension.pressureRate;
  // A rate keeps four decimals: psi/min bounds half a psi apart are only
  // 0.07 bar/min apart, and two decimals would round them together.
  double ground(num v) => double.parse(
    groundClause(
      v,
      c.unit,
      field.dimension,
      units,
    ).toStringAsFixed(rate ? 4 : 2),
  );
  // A whole-number field reads a strict word as the next whole number in:
  // "more than 3 stars" is at least 4, "more than twice" at least three.
  final integral = field.strictCount || field.wholeNumbers;
  // A measured number said at the precision the app shows it compares with
  // the value as shown (issue #4398): "deeper than 27.1 ft" leaves out a dive
  // listed at 27.1 ft, "at least 27.1 ft" takes it in. Its bound is the
  // exact storage value, since the band is drawn around it; the rounded one
  // could shift the band's edge by a third of its width.
  // A unit said other than the diver's is printed in the diver's unit (the
  // value carries no typed unit), where it is no longer on the grid, so it
  // compares exactly, as the printed text would read back.
  final saidUnit = queryUnitOf(c.unit, field.dimension);
  final shownAsSaid =
      saidUnit == null || saidUnit == unitForDimension(field.dimension, units);
  NumberValue at(num said) {
    final grain = integral || !shownAsSaid
        ? null
        : displayGrain(
            said,
            saidUnit,
            field.dimension,
            units,
            decimals: field.field?.displayDecimals,
            finerBelow: field.field?.finerBelow,
          );
    return grain == null
        ? NumberValue(ground(said), null)
        : NumberValue(
            groundClause(said, c.unit, field.dimension, units),
            null,
            grain: grain,
            shown: said.toDouble(),
            belowGrain: displayGrainBelow(
              said,
              saidUnit,
              field.dimension,
              units,
              decimals: field.field?.displayDecimals,
              finerBelow: field.field?.finerBelow,
            ),
          );
  }

  NumberValue? lo;
  NumberValue? hi;
  var loOp = QueryOp.gte;
  var hiOp = QueryOp.lte;
  Object chipValue;
  if (c.op == ClauseOp.between) {
    final raw = c.value;
    if (raw is! List || raw.length != 2 || raw.any((v) => v is! num)) {
      return _fail('invalid');
    }
    var (a, b) = (raw[0] as num, raw[1] as num);
    var (ga, gb) = (ground(a), ground(b));
    if (gb < ga) (a, b, ga, gb) = (b, a, gb, ga);
    if (!field.accepts(ga) || !field.accepts(gb)) return _fail('outOfRange');
    lo = at(a);
    hi = at(b);
    chipValue = [ga, gb];
  } else {
    final raw = c.value;
    if (raw is! num) return _fail('invalid');
    final v = ground(raw);
    chipValue = v;
    // The number said is what must be plausible; an "exactly" band may
    // reach half a unit past the bound.
    if (!field.accepts(v)) return _fail('outOfRange');
    switch (c.op) {
      case ClauseOp.lt:
        if (integral) {
          hi = NumberValue(v.ceilToDouble() - 1, null);
        } else {
          hi = at(raw);
          hiOp = QueryOp.lt;
        }
      case ClauseOp.lte:
        hi = at(raw);
      case ClauseOp.gt:
        if (integral) {
          lo = NumberValue(v.floorToDouble() + 1, null);
        } else {
          lo = at(raw);
          loOp = QueryOp.gt;
        }
      case ClauseOp.gte:
        lo = at(raw);
      case ClauseOp.eq:
        // A measured value is almost never exactly the number said, so
        // "exactly 15 m" is the half unit either side of it in the unit the
        // diver used, the way it would be rounded. SAC is read to a tenth of
        // a bar or a whole psi, so "a SAC of 1.2" is 1.15 to 1.25 bar/min and
        // "20 psi/min" is 19.5 to 20.5. Counts stay exact, and any other
        // measured value is everything shown as the number (#4398). So is a
        // field shown finer below a threshold (visibility, #5214): "exactly
        // 0.5 m" is 0.45 to 0.55, "exactly 2 m" 1.95 to 2.5. A depth shown
        // to a tenth (swell, #5197) is a twentieth either side: "exactly
        // 1 m" is 0.95 to 1.05.
        final half = field.field?.finerBelow != null
            ? 0.0
            : switch (field.dimension) {
                FieldDimension.depth when field.field?.displayDecimals == 1 =>
                  0.05,
                FieldDimension.depth || FieldDimension.temperature => 0.5,
                FieldDimension.pressureRate =>
                  rateUnitSaid(c.unit, units) == PressureUnit.psi ? 0.5 : 0.05,
                _ => 0.0,
              };
        if (half == 0) {
          lo = at(raw);
          hi = at(raw);
        } else {
          lo = NumberValue(ground(raw - half), null);
          hi = NumberValue(ground(raw + half), null);
        }
      default:
        return _fail('invalid');
    }
  }
  // Whole-number fields round inward, so a bound never reaches past what was
  // said: "under 3.5 stars" is at most 3, "at least 3.5" is at least 4.
  if (field.wholeNumbers) {
    lo = lo == null ? null : NumberValue(lo.value.ceilToDouble(), null);
    hi = hi == null ? null : NumberValue(hi.value.floorToDouble(), null);
    // "Exactly 3.5 stars" rounds to at least 4 and at most 3: no whole
    // number lies between, so say so rather than find nothing.
    if (lo != null && hi != null && lo.value > hi.value) {
      return _fail('outOfRange');
    }
  }
  final key = field.path.last;
  final bounds = <QueryNode>[
    if (lo != null) ConditionNode(FieldPath([key]), loOp, lo),
    if (hi != null) ConditionNode(FieldPath([key]), hiOp, hi),
  ];
  // A child field (a tank's O2) scopes both bounds to one row, as the old
  // minO2Percent/maxO2Percent axis did.
  final nodes = field.path.length == 1
      ? bounds
      : <QueryNode>[
          ScopedNode(
            FieldPath(field.path.sublist(0, field.path.length - 1)),
            bounds.length == 1 ? bounds.single : AndNode(bounds),
          ),
        ];
  // A whole-number field reports the bound it applies: "more than 2" is 3.
  if (integral) {
    if (c.op == ClauseOp.gt) chipValue = lo!.value;
    if (c.op == ClauseOp.lt) chipValue = hi!.value;
  }
  // The chip reports the op the query ACTUALLY applies: a whole-number
  // field's strict word became an inclusive bound, so "more than 2 dives"
  // shows as "at least 3"; a measured value keeps the strict word.
  return (
    nodes: nodes,
    chip: ClauseChip(
      field: field,
      op: switch (c.op) {
        ClauseOp.gt when integral => ClauseOp.gte,
        ClauseOp.lt when integral => ClauseOp.lte,
        _ => c.op,
      },
      value: chipValue,
      dimension: field.dimension,
    ),
    error: null,
  );
}
