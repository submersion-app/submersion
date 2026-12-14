import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

/// Bytes of `.DAT` the console sends per block, and of every other file.
const int _datBlockBytes = 72;
const int _otherBlockBytes = 48;

/// How long one block takes, measured from the official app: 1 332 blocks
/// in 332 s.
const Duration _perBlock = Duration(milliseconds: 250);

/// One route on the console: its recording and the files that go with it.
class EncRoute {
  /// Three digits, `001` to `050`.
  final String number;

  /// Size of `<number>.DAT`; 0 for a route that holds GPS fixes only.
  final int datSize;

  /// Size of `<number>.LOC`, or null when the console had no GPS fix.
  final int? locSize;

  /// Size of `<number>.T`, or null.
  final int? settingsSize;

  const EncRoute({
    required this.number,
    required this.datSize,
    this.locSize,
    this.settingsSize,
  });

  /// A copy with the given fields replaced; a null argument keeps the
  /// current value.
  EncRoute copyWith({
    String? number,
    int? datSize,
    int? locSize,
    int? settingsSize,
  }) => EncRoute(
    number: number ?? this.number,
    datSize: datSize ?? this.datSize,
    locSize: locSize ?? this.locSize,
    settingsSize: settingsSize ?? this.settingsSize,
  );

  String get datName => '$number.DAT';
  String get locName => '$number.LOC';
  String get settingsName => '$number.T';

  /// False for a route with GPS fixes but no recording, or a recording too
  /// short to import (fewer than two 36-byte records): nothing to import.
  bool get hasRecording => datSize >= 2 * 36;

  bool get hasGps => (locSize ?? 0) > 0;

  /// Every byte the download fetches.
  int get totalBytes => datSize + (locSize ?? 0) + (settingsSize ?? 0);

  /// About how long the download takes.
  Duration get estimatedDuration {
    int blocks(int? size, int per) =>
        size == null || size == 0 ? 0 : (size + per - 1) ~/ per;
    final count =
        blocks(datSize, _datBlockBytes) +
        blocks(locSize, _otherBlockBytes) +
        blocks(settingsSize, _otherBlockBytes);
    return _perBlock * count;
  }
}

final _routeFile = RegExp(r'^(\d{3})\.(DAT|LOC|T)$', caseSensitive: false);

/// The routes in a console listing, highest number first. The console reuses
/// its numbers (`001` to `050`) and the listing has no dates, so this is not
/// newest first once the numbers wrap. Files that belong to no route (the
/// console's own settings) are left out.
List<EncRoute> encRoutesFrom(List<EncFileEntry> entries) {
  final sizes = <String, Map<String, int>>{};
  for (final entry in entries) {
    final match = _routeFile.firstMatch(entry.name);
    if (match == null) continue;
    (sizes[match.group(1)!] ??= {})[match.group(2)!.toUpperCase()] = entry.size;
  }
  final routes = [
    for (final MapEntry(key: number, value: files) in sizes.entries)
      if (files.containsKey('DAT') || files.containsKey('LOC'))
        EncRoute(
          number: number,
          datSize: files['DAT'] ?? 0,
          locSize: files['LOC'],
          settingsSize: files['T'],
        ),
  ]..sort((a, b) => b.number.compareTo(a.number));
  return List.unmodifiable(routes);
}

/// Whether [route] is already in the log (design spec
/// 2026-12-09-seacraft-enc-ble-import-design.md, D9): a stored ENC route
/// shares its key and holds exactly as many samples as its `.DAT` has
/// records. [storedPointCounts] maps a route key (`enc:<nnn>`) to the sample
/// counts of the stored routes with that key.
///
/// A route imported from the official app's CSV has fewer samples than its
/// `.DAT` (that export drops records), so it counts as not imported and its
/// download proposes an update.
bool isEncRouteImported(
  EncRoute route,
  Map<String, Set<int>> storedPointCounts,
) {
  if (!route.hasRecording) return false;
  final counts = storedPointCounts['enc:${route.number}'];
  return counts != null && counts.contains(route.datSize ~/ 36);
}

/// The routes to preselect: every one with a recording not yet imported.
Set<String> preselectedEncRoutes(
  List<EncRoute> routes,
  Map<String, Set<int>> storedPointCounts,
) => {
  for (final route in routes)
    if (route.hasRecording && !isEncRouteImported(route, storedPointCounts))
      route.number,
};
