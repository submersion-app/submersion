import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/shared/unit_converters.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// The Dives sheet's visibility range cells (issue #3226): a band-picked
/// dive's ends, empty beside a measurement, which every reader prefers.
List<String> visibilityRangeCells(Dive dive) => dive.visibilityMeters == null
    ? [
        dive.visibilityMinMeters?.toStringAsFixed(1) ?? '',
        dive.visibilityMaxMeters?.toStringAsFixed(1) ?? '',
      ]
    : const ['', ''];

/// The Dives sheet's swell headers (issue #5197), in [unit].
List<String> swellHeaders(DepthUnit unit) => [
  'Swell Height (${unit.symbol})',
  'Swell Min (${unit.symbol})',
  'Swell Max (${unit.symbol})',
];

/// A swell band edge in [unit], as the chip captions show it: up to two
/// decimals in metres, trailing zeros dropped, so 1.25 m stays on its edge;
/// one in feet ("1.6-4.1 ft").
String _edge(double? meters, DepthUnit unit) {
  if (meters == null) return '';
  final digits = unit == DepthUnit.meters ? 2 : 1;
  final text = DepthUnit.meters.convert(meters, unit).toStringAsFixed(digits);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// The Dives sheet's swell cells: a height, or a band pick's range, never
/// both (issue #5197).
List<String> swellCells(Dive dive, DepthUnit unit) {
  final height = dive.swellHeight;
  if (height != null) return [convertDepth(height, unit), '', ''];
  return [
    '',
    _edge(dive.swellMinMeters, unit),
    _edge(dive.swellMaxMeters, unit),
  ];
}
