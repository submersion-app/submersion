import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';

/// One weight in the Trim Calculator's Your lead (issue #5028): the
/// calculator's own copy of a logged or planned weight, changed in place and
/// never written back.
class TrimLeadRow {
  const TrimLeadRow({
    required this.id,
    required this.label,
    required this.kg,
    required this.spot,
    required this.lateral,
    this.weightType,
    this.pieceIds = const [],
  });

  /// The id of the element it stands for in the scene.
  final String id;
  final String label;
  final WeightType? weightType;
  final double kg;
  final TrimSpot spot;

  /// Left, right, or centre: on a sided spot, split evenly.
  final TrimLateral lateral;

  /// The artwork drawn for it where it was logged; empty once it moves.
  final List<String> pieceIds;

  TrimLeadRow copyWith({
    double? kg,
    TrimSpot? spot,
    TrimLateral? lateral,
    List<String>? pieceIds,
  }) => TrimLeadRow(
    id: id,
    label: label,
    weightType: weightType,
    kg: kg ?? this.kg,
    spot: spot ?? this.spot,
    lateral: lateral ?? this.lateral,
    pieceIds: pieceIds ?? this.pieceIds,
  );

  TrimElement toElement() => TrimElement(
    id: id,
    label: label,
    kind: TrimElementKind.lead,
    sinkKg: kg,
    spot: spot,
    lateral: lateral,
    weightType: weightType,
    pieceIds: pieceIds,
  );

  /// Whether [e] is a weight a row stands for: lead with no equipment item
  /// behind it. Lead built into gear (a weighted backplate) is gear.
  static bool standsFor(TrimElement e) =>
      e.kind == TrimElementKind.lead && e.itemId == null;

  /// The rows for [scene]'s weights, in its order.
  static List<TrimLeadRow> fromScene(TrimScene scene) => [
    for (final e in scene.elements)
      if (standsFor(e))
        TrimLeadRow(
          id: e.id,
          label: e.label,
          weightType: e.weightType,
          kg: e.sinkKg,
          spot: e.spot,
          lateral: e.lateral,
          pieceIds: e.pieceIds,
        ),
  ];
}
