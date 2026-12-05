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

  // Issue #5374 review: an unlocked item in the list's pane with another
  // item's page pushed above it. Each page tells the slot about its own
  // sitting only, so the one on top locking leaves the pane's in place.
  test('each page adds and takes away only its own sitting', () {
    final pane = EditSession<EquipmentItem>(item);
    addTearDown(pane.dispose);
    final pushed = EditSession<EquipmentItem>(item.copyWith(id: 'g2'));
    addTearDown(pushed.dispose);
    final paneOpen = open(pane);
    final pushedOpen = OpenGearSitting(
      equipmentId: 'g2',
      session: pushed,
      showPhotosCard: () {},
    );

    var slot = withOpenGearSitting(const [], told: null, open: paneOpen);
    slot = withOpenGearSitting(slot, told: null, open: pushedOpen);
    expect(openGearSittingFor(slot, 'g1'), paneOpen);
    expect(openGearSittingFor(slot, 'g2'), pushedOpen);

    slot = withOpenGearSitting(slot, told: pushed, open: null);
    expect(openGearSittingFor(slot, 'g1'), paneOpen);
    expect(openGearSittingFor(slot, 'g2'), isNull);
  });

  test('a new sitting on the same page replaces its old one', () {
    final first = EditSession<EquipmentItem>(item);
    addTearDown(first.dispose);
    final second = EditSession<EquipmentItem>(item);
    addTearDown(second.dispose);
    var slot = withOpenGearSitting(const [], told: null, open: open(first));
    slot = withOpenGearSitting(slot, told: first, open: open(second));
    expect(slot, hasLength(1));
    expect(openGearSittingFor(slot, 'g1')?.session, second);
  });
}
