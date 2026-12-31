import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/query/equipment_filter_query.dart';
import 'package:submersion/features/equipment/query/service_due_within_query.dart';

/// Every value in [node], depth first.
Iterable<QueryValue> _values(QueryNode node) sync* {
  switch (node) {
    case AndNode(:final children) || OrNode(:final children):
      for (final c in children) {
        yield* _values(c);
      }
    case NotNode(:final child):
      yield* _values(child);
    case ConditionNode(:final value):
      if (value is ListValue) {
        yield* value.items;
      } else if (value != null) {
        yield value;
      }
    case ScopedNode() || TextNode():
      break;
  }
}

/// The "due within N days" status choice (#1713) lowers to overdue gear or
/// gear whose soonest dated clock is at most N days out, as a count of days
/// the query works out when it runs.
void main() {
  const within = EquipmentFilterState(
    serviceDue: ServiceDueFilter.withinDays,
    serviceDueWithinDays: 14,
  );

  test('serviceDueWithinNode is overdue or due in at most N days', () {
    expect(
      serviceDueWithinNode(14),
      OrNode([
        ConditionNode(
          FieldPath(['serviceDue']),
          QueryOp.eq,
          const EnumValue('overdue'),
        ),
        ConditionNode(
          FieldPath(['serviceDueInDays']),
          QueryOp.lte,
          const NumberValue(14, null),
        ),
      ]),
    );
  });

  test('withinDays lowers to overdue or due in at most N days', () {
    final node = within.toQuery()!;
    expect(node, isA<AndNode>());
    expect((node as AndNode).children, contains(serviceDueWithinNode(14)));
  });

  test('the saved query holds a number, not a date', () {
    final values = _values(within.toSavedQuery()!).toList();
    expect(values.whereType<DateValue>(), isEmpty);
    expect(values.whereType<DateRangeValue>(), isEmpty);
    expect(values, contains(const NumberValue(14, null)));
  });

  test('the window constants match the design', () {
    expect(kServiceDueWithinMinDays, 1);
    expect(kServiceDueWithinMaxDays, 3650);
    expect(kDefaultServiceDueWithinDays, 30);
    expect(kServiceDueWithinPresets, [7, 14, 30, 90]);
  });

  group('serviceDueWithinDaysOf', () {
    final overdue = ConditionNode(
      FieldPath(['serviceDue']),
      QueryOp.eq,
      const EnumValue('overdue'),
    );
    ConditionNode inDays(double n) => ConditionNode(
      FieldPath(['serviceDueInDays']),
      QueryOp.lte,
      NumberValue(n, null),
    );

    test('reads back the window serviceDueWithinNode built', () {
      expect(serviceDueWithinDaysOf(serviceDueWithinNode(14)), 14);
      expect(serviceDueWithinDaysOf(serviceDueWithinNode(0)), 0);
    });

    test('any other shape is not the windowed condition', () {
      expect(serviceDueWithinDaysOf(overdue), isNull);
      expect(serviceDueWithinDaysOf(inDays(14)), isNull);
      expect(serviceDueWithinDaysOf(OrNode([inDays(14), overdue])), isNull);
      expect(serviceDueWithinDaysOf(OrNode([overdue, inDays(14.5)])), isNull);
      expect(
        serviceDueWithinDaysOf(
          OrNode([
            ConditionNode(
              FieldPath(['serviceDue']),
              QueryOp.eq,
              const EnumValue('dueSoon'),
            ),
            inDays(14),
          ]),
        ),
        isNull,
      );
      expect(serviceDueWithinDaysOf(AndNode([overdue, inDays(14)])), isNull);
    });
  });
}
