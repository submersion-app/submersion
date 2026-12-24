import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_components_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_block.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_notice.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/first_stage_fixtures.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The Details editor of a regulator set shows its first stage's values in
/// place of the inputs for them (issue #5807).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final dst = gearWith('dst', EquipmentType.firstStage, attrs: {'lp_ports': 4});
  final ports = find.byKey(const ValueKey('attr-field-lp_ports'));
  final weight = find.byKey(const ValueKey('attr-field-dry_weight_kg'));

  Future<EditSession<EquipmentItem>> pump(
    WidgetTester tester,
    List<EquipmentItem> parts,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2600);
    addTearDown(tester.view.reset);
    final session = EditSession(
      gearWith('set', EquipmentType.regulator, attrs: {'lp_ports': 5}),
    );
    addTearDown(session.dispose);
    gearItemComponentsList
      ..loadNone(session)
      ..set(session, partsOf('set', parts));
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          activeEquipmentProvider.overrideWith((ref) async => const []),
          equipmentDiveCountProvider('set').overrideWith((ref) async => 0),
          equipmentTripCountProvider('set').overrideWith((ref) async => 0),
          equipmentComponentsProvider(
            'set',
          ).overrideWith((ref) async => const []),
          equipmentItemProvider('dst').overrideWith((ref) async => dst),
        ],
        child: SingleChildScrollView(
          child: GearItemDetailsEditor(session: session),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('a regulator with no first stage keeps the inputs', (
    tester,
  ) async {
    await pump(tester, const []);

    expect(ports, findsOneWidget);
    expect(weight, findsOneWidget);
    expect(find.byType(FirstStageSpecsBlock), findsNothing);
  });

  testWidgets('a set has the stage\'s block and its own other inputs', (
    tester,
  ) async {
    await pump(tester, [dst]);

    expect(ports, findsNothing);
    expect(weight, findsOneWidget);
    expect(find.byType(FirstStageSpecsBlock), findsOneWidget);
    expect(find.byType(FirstStageSpecsNotice), findsOneWidget);
  });

  testWidgets('a stage added or removed in the sitting shows at once', (
    tester,
  ) async {
    final session = await pump(tester, const []);
    gearItemComponentsList.set(session, partsOf('set', [dst]));
    await tester.pumpAndSettle();
    expect(find.byType(FirstStageSpecsBlock), findsOneWidget);
    expect(ports, findsNothing);

    gearItemComponentsList.set(session, const []);
    await tester.pumpAndSettle();
    expect(find.byType(FirstStageSpecsBlock), findsNothing);
    expect(ports, findsOneWidget);
  });

  testWidgets('Move in the editor holds the change', (tester) async {
    final session = await pump(tester, [dst]);
    await tester.tap(find.byKey(const ValueKey('first-stage-move')));
    await tester.pumpAndSettle();
    // Its 4 ports and the set's 5 differ, so the sheet asked.
    await tester.tap(find.byKey(const ValueKey('first-stage-move-confirm')));
    await tester.pumpAndSettle();

    expect(curatedValues(session.working), isEmpty);
    expect(find.byType(FirstStageSpecsNotice), findsNothing);
  });
}
