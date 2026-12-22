import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';

/// A weight in the Trim Calculator's Your lead (issue #5028).
void main() {
  TrimScene scene(List<TrimElement> elements) => TrimScene(
    elements: elements,
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: 0,
  );

  const pocket = TrimElement(
    id: 'weight:w1',
    label: 'Pockets',
    kind: TrimElementKind.lead,
    sinkKg: 3,
    spot: TrimSpot.hipPockets,
    lateral: TrimLateral.left,
    weightType: WeightType.integrated,
    pieceIds: ['weights_hip_side'],
  );
  const ballast = TrimElement(
    id: 'gear-lead:bp',
    label: 'Weighted backplate',
    kind: TrimElementKind.lead,
    sinkKg: 1,
    spot: TrimSpot.backplate,
    itemId: 'bp',
  );
  const light = TrimElement(
    id: 'gear:l',
    label: 'Light',
    kind: TrimElementKind.gear,
    sinkKg: 0.5,
    spot: TrimSpot.hipPockets,
  );

  test('rows stand for logged weights only, not ballast or gear', () {
    final rows = TrimLeadRow.fromScene(scene(const [pocket, ballast, light]));
    expect(rows.map((r) => r.id), ['weight:w1']);
    expect(TrimLeadRow.standsFor(ballast), isFalse);
  });

  test('a row turns back into the element it came from', () {
    final row = TrimLeadRow.fromScene(scene(const [pocket])).single;
    final e = row.toElement();
    expect(e.id, pocket.id);
    expect(e.sinkKg, 3);
    expect(e.spot, TrimSpot.hipPockets);
    expect(e.lateral, TrimLateral.left);
    expect(e.weightType, WeightType.integrated);
    expect(e.pieceIds, pocket.pieceIds);
  });
}
