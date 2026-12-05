import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/open_gear_sitting_provider.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// What a photo dropped on a gear item does under the item's lock (issue
/// #5374).
void main() {
  final item = EquipmentItem(
    id: 'g1',
    name: 'Apex',
    type: EquipmentType.regulator,
    createdAt: DateTime(2026),
  );

  OpenGearSitting open(EditSession<EquipmentItem> session) => OpenGearSitting(
    equipmentId: 'g1',
    session: session,
    showPhotosCard: () {},
  );

  test('a locked item, page or pane: refused', () {
    expect(
      gearDropAnswer(open: null, equipmentId: 'g1'),
      GearDropAnswer.refuse,
    );
  });

  test("in a sitting on that item: held; on another item's: refused", () {
    final session = EditSession<EquipmentItem>(item);
    addTearDown(session.dispose);
    expect(
      gearDropAnswer(open: open(session), equipmentId: 'g1'),
      GearDropAnswer.hold,
    );
    expect(
      gearDropAnswer(open: open(session), equipmentId: 'g2'),
      GearDropAnswer.refuse,
    );
  });

  test('a sitting being saved, or ended: refused', () {
    final saving = EditSession<EquipmentItem>(item)..freeze();
    addTearDown(saving.dispose);
    expect(
      gearDropAnswer(open: open(saving), equipmentId: 'g1'),
      GearDropAnswer.refuse,
    );
    final ended = EditSession<EquipmentItem>(item)..dispose();
    expect(
      gearDropAnswer(open: open(ended), equipmentId: 'g1'),
      GearDropAnswer.refuse,
    );
  });
}
