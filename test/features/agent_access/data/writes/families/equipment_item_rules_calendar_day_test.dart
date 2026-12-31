import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';

/// A fill card's expiry is stored as its day's midnight in UTC (issue #6093):
/// an agent that sends another moment is told so, rather than having it read
/// as a different day.
void main() {
  String expires(DateTime at) =>
      '[{"key":"expires_on","value_num":${at.millisecondsSinceEpoch}}]';

  test('midnight in UTC is accepted', () {
    expect(
      attributeProblem(
        expires(DateTime.utc(2027, 6, 30)),
        EquipmentType.fillCard,
      ),
      isNull,
    );
  });

  test('another moment is refused', () {
    expect(
      attributeProblem(
        expires(DateTime.utc(2027, 6, 29, 23)),
        EquipmentType.fillCard,
      ),
      'attributes: expires_on takes value_num as the day\'s midnight in UTC, '
      'in epoch milliseconds.',
    );
  });
}
