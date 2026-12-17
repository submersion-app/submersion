/// Unit type categories for dive-related measurements.
enum UnitType { depth, temperature, pressure, volume, weight }

/// Specific unit values that may appear in CSV data.
enum DetectedUnit {
  meters,
  feet,
  celsius,
  fahrenheit,
  bar,
  psi,
  liters,
  cubicFeet,
  kilograms,
  pounds,
}

/// How the unit was determined.
enum UnitSource { header, preset, heuristic, userOverride }

/// Unit detection result for a single CSV column.
class ColumnUnitDetection {
  final String columnName;
  final UnitType unitType;
  final DetectedUnit detected;
  final UnitSource source;
  final double confidence;

  const ColumnUnitDetection({
    required this.columnName,
    required this.unitType,
    required this.detected,
    required this.source,
    required this.confidence,
  });

  /// Returns true when the detected unit is imperial/non-SI and requires
  /// conversion before storage (feet, fahrenheit, psi, cubicFeet, pounds).
  bool get needsConversion {
    switch (detected) {
      case DetectedUnit.feet:
      case DetectedUnit.fahrenheit:
      case DetectedUnit.psi:
      case DetectedUnit.cubicFeet:
      case DetectedUnit.pounds:
        return true;
      case DetectedUnit.meters:
      case DetectedUnit.celsius:
      case DetectedUnit.bar:
      case DetectedUnit.liters:
      case DetectedUnit.kilograms:
        return false;
    }
  }
}

/// Detects units from CSV column headers, presets, or value heuristics.
///
/// Detection is per-column, not global.
class UnitDetector {
  const UnitDetector();

  // ---------------------------------------------------------------------------
  // Regex to extract a bracketed unit suffix from a header string.
  // Matches the last [...] in the header (after optional parenthesised groups).
  static final _bracketedUnit = RegExp(r'\[([^\]]+)\]\s*$');

  // ---------------------------------------------------------------------------
  /// Parse a bracketed unit suffix from a column header.
  ///
  /// Handles headers like `maxdepth [m]`, `watertemp [F]`, and
  /// `startpressure (1) [psi]`. Returns null when no recognised unit is found.
  ColumnUnitDetection? parseHeaderUnit(String header) {
    final match = _bracketedUnit.firstMatch(header);
    if (match == null) return null;

    final rawUnit = match.group(1)!.trim().toLowerCase();
    final unitAndType = resolveUnitToken(rawUnit);
    if (unitAndType == null) return null;

    return ColumnUnitDetection(
      columnName: header,
      unitType: unitAndType.$2,
      detected: unitAndType.$1,
      source: UnitSource.header,
      confidence: 1.0,
    );
  }

  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  /// Map a field name to its [UnitType] by checking for known substrings.
  ///
  /// Returns null for fields that do not carry a physical unit (e.g. date, notes).
  static UnitType? unitTypeForField(String fieldName) {
    final lower = fieldName.toLowerCase();
    if (lower.contains('depth')) return UnitType.depth;
    if (lower.contains('temp')) return UnitType.temperature;
    if (lower.contains('pressure')) return UnitType.pressure;
    if (lower.contains('volume')) return UnitType.volume;
    if (lower.contains('weight')) return UnitType.weight;
    return null;
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Resolve a lowercase unit token to a ([DetectedUnit], [UnitType]) pair.
  ///
  /// Returns null for unrecognised tokens.
  static (DetectedUnit, UnitType)? resolveUnitToken(String unit) {
    switch (unit) {
      case 'm':
      case 'meters':
        return (DetectedUnit.meters, UnitType.depth);
      case 'ft':
      case 'feet':
        return (DetectedUnit.feet, UnitType.depth);
      case 'c':
      case 'celsius':
        return (DetectedUnit.celsius, UnitType.temperature);
      case 'f':
      case 'fahrenheit':
        return (DetectedUnit.fahrenheit, UnitType.temperature);
      case 'bar':
        return (DetectedUnit.bar, UnitType.pressure);
      case 'psi':
        return (DetectedUnit.psi, UnitType.pressure);
      case 'l':
      case 'liters':
      case 'litres':
        return (DetectedUnit.liters, UnitType.volume);
      case 'cuft':
        return (DetectedUnit.cubicFeet, UnitType.volume);
      case 'kg':
      case 'kilograms':
        return (DetectedUnit.kilograms, UnitType.weight);
      case 'lbs':
      case 'pounds':
        return (DetectedUnit.pounds, UnitType.weight);
      default:
        return null;
    }
  }
}
