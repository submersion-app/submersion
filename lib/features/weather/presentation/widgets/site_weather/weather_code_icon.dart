import 'package:flutter/material.dart';

/// The daytime sky a WMO [code] stands for.
///
/// Follows `wmoCodeLabel`, which holds the words. A code neither knows gets a
/// dash, so an unknown sky never looks like a clear one.
IconData weatherCodeIcon(int? code) => switch (code ?? -1) {
  0 || 1 => Icons.wb_sunny_outlined,
  2 => Icons.wb_cloudy_outlined,
  3 => Icons.cloud,
  45 || 48 => Icons.foggy,
  >= 51 && <= 57 => Icons.grain,
  >= 61 && <= 67 || >= 80 && <= 82 => Icons.water_drop_outlined,
  >= 71 && <= 77 || 85 || 86 => Icons.ac_unit,
  95 || 96 || 99 => Icons.thunderstorm_outlined,
  _ => Icons.remove,
};
