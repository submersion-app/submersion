import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';

/// A DIN thread is written only beside a DIN connection (issue #5808): an
/// agent is told so, rather than seeing the save drop it without a word.
void main() {
  test('a thread beside a DIN connection is accepted', () {
    const attrs =
        '[{"key":"connection","value_text":"din"},'
        '{"key":"din_thread","value_text":"m26x2"}]';
    expect(attributeProblem(attrs, EquipmentType.firstStage), isNull);
  });

  test('a thread beside a yoke connection is refused', () {
    const attrs =
        '[{"key":"connection","value_text":"yoke"},'
        '{"key":"din_thread","value_text":"m26x2"}]';
    expect(
      attributeProblem(attrs, EquipmentType.regulator),
      'attributes: din_thread is kept only while connection is din.',
    );
  });

  test('a thread with no connection is refused', () {
    const attrs = '[{"key":"din_thread","value_text":"g58_300"}]';
    expect(
      attributeProblem(attrs, EquipmentType.firstStage),
      'attributes: din_thread is kept only while connection is din.',
    );
  });

  test('a custom din_thread field is the agent\'s own and is accepted', () {
    const attrs =
        '[{"key":"connection","value_text":"yoke"},'
        '{"key":"din_thread","is_custom":true,"value_text":"mine"}]';
    expect(attributeProblem(attrs, EquipmentType.regulator), isNull);
  });
}
