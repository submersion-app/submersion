/// What the unit converter is converting, in the order its tile grid shows,
/// reading across each row.
///
/// The first seven are plain metric/imperial pairs. [cylinder] and [sacRmv]
/// are the dive-aware ones a generic converter gets wrong: a cylinder's rated
/// cuft is not a gas volume to be turned into litres, and a pressure rate
/// means nothing without the cylinder it was measured on.
enum ConverterCategory {
  depth,
  pressure,
  temperature,
  weight,
  gasVolume,
  altitude,
  distance,
  cylinder,
  sacRmv;

  /// Stable identifier, persisted as the last category used. Never derived
  /// from [name] at the call site, so renaming a value cannot orphan what a
  /// device already stored.
  String get id => switch (this) {
    gasVolume => 'gas-volume',
    sacRmv => 'sac-rmv',
    _ => name,
  };

  /// The category stored as [id], or null for a missing or unknown one (a
  /// value written by a newer build).
  static ConverterCategory? fromId(String? id) {
    for (final c in values) {
      if (c.id == id) return c;
    }
    return null;
  }
}
