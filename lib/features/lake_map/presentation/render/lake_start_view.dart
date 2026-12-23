import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

/// Where the 3D lake map starts: the camera position in the lake's local
/// frame (x east, y up from the water surface, z north) and its pitch.
typedef LakeStartView = ({vm.Vector3 position, double pitch});

/// The usual downward look, in radians below the horizon.
const double _basePitch = 0.45;

/// How far below the middle of the picture the lake's centre may sit before
/// the camera tilts further down, in radians.
const double _maxCentreBelowMiddle = 15 * math.pi / 180;

/// South of a lake that reaches [halfX] metres east and west and [halfZ]
/// metres north and south of its centre, looking north.
///
/// The camera stays at least 2'000 m up, clear of steep shores whose tiles
/// are not loaded yet. Over a small lake that height would put the whole
/// lake below the picture at the usual pitch, so the camera then looks
/// further down, just enough to keep the lake's centre in the picture.
LakeStartView lakeStartView({required double halfX, required double halfZ}) {
  final reach = math.max(halfX, halfZ);
  final height = math.max(2000.0, reach * 0.6);
  final back = halfZ + reach * 0.6;
  final centreBelow = math.atan2(height, back);
  final pitch = -math.max(_basePitch, centreBelow - _maxCentreBelowMiddle);
  return (position: vm.Vector3(0, height, -back), pitch: pitch);
}
