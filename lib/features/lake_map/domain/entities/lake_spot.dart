import 'package:equatable/equatable.dart';

/// A spot on a lake's terrain (issue #6220): WGS84, and its height above the
/// water level in metres, negative on the lake bed.
class LakeSpot extends Equatable {
  const LakeSpot({
    required this.longitude,
    required this.latitude,
    required this.elevationMeters,
  });

  final double longitude;
  final double latitude;
  final double elevationMeters;

  /// Whether the spot is on dry land.
  bool get aboveWater => elevationMeters > 0;

  @override
  List<Object?> get props => [longitude, latitude, elevationMeters];
}
