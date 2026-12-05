import 'package:submersion/core/query/domain/query_node.dart';

/// The smallest "due within" window the filter sheet accepts, in days.
const int kServiceDueWithinMinDays = 1;

/// The largest window, the same bound Explore's due-in-days clause keeps.
const int kServiceDueWithinMaxDays = 3650;

/// The window the sheet opens at the first time the chip is chosen.
const int kDefaultServiceDueWithinDays = 30;

/// The preset windows the sheet offers beside its number field.
const List<int> kServiceDueWithinPresets = [7, 14, 30, 90];

/// Gear overdue for service by any clock, or whose soonest dated clock falls
/// due in at most [days] whole days from now (issue #1713).
///
/// The one lowering the filter panel's "Due within" choice and Explore's
/// due-in-days clause share, so both give the same answer. `serviceDueInDays`
/// is worked out when the query runs, so a saved window stays relative.
QueryNode serviceDueWithinNode(int days) => OrNode([
  ConditionNode(
    FieldPath(['serviceDue']),
    QueryOp.eq,
    const EnumValue('overdue'),
  ),
  ConditionNode(
    FieldPath(['serviceDueInDays']),
    QueryOp.lte,
    NumberValue(days.toDouble(), null),
  ),
]);

/// The window of [node] when it is exactly the condition
/// [serviceDueWithinNode] builds, else null. Explore hands its due-in-days
/// clause to the equipment list through this, so the list shows it as the
/// "Due within" choice the filter sheet makes.
int? serviceDueWithinDaysOf(QueryNode node) {
  if (node is! OrNode || node.children.length != 2) return null;
  final last = node.children.last;
  if (last is! ConditionNode) return null;
  final value = last.value;
  if (value is! NumberValue) return null;
  final days = value.value.toInt();
  return serviceDueWithinNode(days) == node ? days : null;
}
