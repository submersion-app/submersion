import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A record's full name, as the Records page titles it.
String mapRecordTitle(MapRecordKind kind, AppLocalizations l10n) =>
    switch (kind) {
      MapRecordKind.deepest => l10n.insights_records_deepestDive,
      MapRecordKind.longest => l10n.insights_records_longestDive,
      MapRecordKind.coldest => l10n.insights_records_coldestDive,
      MapRecordKind.warmest => l10n.insights_records_warmestDive,
      MapRecordKind.shallowest => l10n.insights_records_shallowestDive,
      MapRecordKind.first => l10n.insights_records_firstDive,
      MapRecordKind.last => l10n.insights_records_mostRecentDive,
      MapRecordKind.northernmost => l10n.insights_map_record_northernmost,
      MapRecordKind.southernmost => l10n.insights_map_record_southernmost,
      MapRecordKind.highestAltitude => l10n.insights_map_record_highestAltitude,
    };

/// A record's name short enough for a flag on the map.
String mapRecordShortName(MapRecordKind kind, AppLocalizations l10n) =>
    switch (kind) {
      MapRecordKind.deepest => l10n.insights_map_record_short_deepest,
      MapRecordKind.longest => l10n.insights_map_record_short_longest,
      MapRecordKind.coldest => l10n.insights_map_record_short_coldest,
      MapRecordKind.warmest => l10n.insights_map_record_short_warmest,
      MapRecordKind.shallowest => l10n.insights_map_record_short_shallowest,
      MapRecordKind.first => l10n.insights_map_record_short_first,
      MapRecordKind.last => l10n.insights_map_record_short_last,
      MapRecordKind.northernmost => l10n.insights_map_record_short_northernmost,
      MapRecordKind.southernmost => l10n.insights_map_record_short_southernmost,
      MapRecordKind.highestAltitude =>
        l10n.insights_map_record_short_highestAltitude,
    };

/// A record's value in the diver's units, or null for a record that is a
/// dive and not a number (first, latest, northernmost, southernmost).
String? mapRecordValue(
  MapRecordEntry entry,
  AppLocalizations l10n,
  UnitFormatter units,
) {
  final value = entry.value;
  if (value == null) return null;
  return switch (entry.kind) {
    MapRecordKind.deepest ||
    MapRecordKind.shallowest => units.formatDepth(value),
    // Whole minutes, as the Records page shows the longest dive.
    MapRecordKind.longest => l10n.insights_records_longestDiveValue(
      value ~/ 60,
    ),
    MapRecordKind.coldest ||
    MapRecordKind.warmest => units.formatTemperature(value),
    MapRecordKind.highestAltitude => units.formatAltitude(value),
    MapRecordKind.first ||
    MapRecordKind.last ||
    MapRecordKind.northernmost ||
    MapRecordKind.southernmost => null,
  };
}

/// What a flag says on the map: its first record, with the value when it
/// has one.
String mapRecordFlagText(
  MapRecordEntry entry,
  AppLocalizations l10n,
  UnitFormatter units,
) {
  final name = mapRecordShortName(entry.kind, l10n);
  final value = mapRecordValue(entry, l10n, units);
  return value == null ? name : l10n.insights_map_record_flag(name, value);
}

/// [parts] as one phrase, joined with the language's own separator: the
/// map's "{a}, {b}" pattern, which each translation writes its own way
/// (Japanese and Chinese do not join with a Latin comma and a space).
String mapListJoin(AppLocalizations l10n, Iterable<String> parts) {
  final list = parts.toList();
  if (list.isEmpty) return '';
  return list.reduce((a, b) => l10n.insights_map_semantics_mark(a, b));
}
