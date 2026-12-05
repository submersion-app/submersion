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

  OpenGearSitting open(
    EditSession<EquipmentItem>? session, {
    Object page = 'page',
    String equipmentId = 'g1',
  }) => OpenGearSitting(
    page: page,
    equipmentId: equipmentId,
    session: session,
    showPhotosCard: () {},
  );

  test('no page on the item, or a locked one: refused', () {
    expect(
      gearDropAnswer(open: null, equipmentId: 'g1'),
      GearDropAnswer.refuse,
    );
    expect(
      gearDropAnswer(open: open(null), equipmentId: 'g1'),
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

  // Issue #5374 review: two gear pages alive at once, such as an item in
  // the list's pane and a page pushed above it.
  test('each page changes only its own entry', () {
    final pane = EditSession<EquipmentItem>(item);
    addTearDown(pane.dispose);
    final pushed = EditSession<EquipmentItem>(item.copyWith(id: 'g2'));
    addTearDown(pushed.dispose);

    var pages = withGearPage(
      const [],
      page: 'pane',
      entry: open(pane, page: 'pane'),
    );
    pages = withGearPage(
      pages,
      page: 'top',
      entry: open(pushed, page: 'top', equipmentId: 'g2'),
    );
    // The page on top locks: the pane keeps its sitting.
    pages = withGearPage(
      pages,
      page: 'top',
      entry: open(null, page: 'top', equipmentId: 'g2'),
    );
    expect(openGearSittingFor(pages, 'g1')?.session, pane);
    expect(openGearSittingFor(pages, 'g2')?.session, isNull);

    // The page on top goes.
    pages = withGearPage(pages, page: 'top', entry: null);
    expect(pages.map((p) => p.page), ['pane']);
  });

  test('a locked page above an unlocked pane on the same item refuses', () {
    final pane = EditSession<EquipmentItem>(item);
    addTearDown(pane.dispose);
    var pages = withGearPage(
      const [],
      page: 'pane',
      entry: open(pane, page: 'pane'),
    );
    pages = withGearPage(
      pages,
      page: 'top',
      entry: open(null, page: 'top'),
    );
    expect(
      gearDropAnswer(open: openGearSittingFor(pages, 'g1'), equipmentId: 'g1'),
      GearDropAnswer.refuse,
    );

    // Unlocking the pane again keeps it below the page on top.
    pages = withGearPage(
      pages,
      page: 'pane',
      entry: open(pane, page: 'pane'),
    );
    expect(openGearSittingFor(pages, 'g1')?.page, 'top');
  });
}
