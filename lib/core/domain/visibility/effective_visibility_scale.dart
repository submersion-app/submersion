import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';

/// The scale a dive's visibility reads on (issue #5543): [tripScale], the
/// scale of its trip or that trip's valid parent, when there is one; else
/// the diver's scale for [waterType] (the dive's own, else its site's).
///
/// A trip scale replaces every water type's: a trip is one place, and a
/// diver who sets Tropical on a trip means every dive on it.
VisibilityScale effectiveVisibilityScale({
  required VisibilityScales diverScales,
  required WaterType? waterType,
  required VisibilityScale? tripScale,
}) => tripScale ?? diverScales.forWaterType(waterType);
