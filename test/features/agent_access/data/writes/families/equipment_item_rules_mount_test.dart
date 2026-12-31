import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';

/// A choice is checked against the item type's own list (issue #1808): only
/// instruments offer a naked mount, though all three types share the key.
void main() {
  const naked = '[{"key":"mount","value_text":"naked"}]';

  test('naked is accepted on an instrument', () {
    expect(attributeProblem(naked, EquipmentType.instrument), isNull);
  });

  test('naked is refused on a dive computer, naming its own choices', () {
    expect(
      attributeProblem(naked, EquipmentType.computer),
      'attributes: mount takes one of wrist, console, hud.',
    );
  });

  test('naked is refused on a compass, naming its own choices', () {
    expect(
      attributeProblem(naked, EquipmentType.compass),
      'attributes: mount takes one of wrist, console, hud.',
    );
  });

  test('a shared mount is still accepted on every type', () {
    const console = '[{"key":"mount","value_text":"console"}]';
    for (final type in [
      EquipmentType.computer,
      EquipmentType.instrument,
      EquipmentType.compass,
    ]) {
      expect(attributeProblem(console, type), isNull, reason: type.name);
    }
  });
}
