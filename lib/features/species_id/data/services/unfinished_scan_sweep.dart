import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';

/// Where this device keeps the moment it first carried scans on (issue
/// #5334). On this device only: never synced.
const carryOnCutoffKey = 'species_id_carry_on_cutoff_ms';

/// The moment this device first carried scans on, written on first use and
/// never moved after (issue #5334). A scan last worked on before it was left
/// unfinished by an older version, which never meant to carry it on: it
/// resumes when the diver opens the video, not by itself.
Future<DateTime> carryOnCutoff(
  SharedPreferences prefs,
  DateTime Function() now,
) async {
  final stored = prefs.getInt(carryOnCutoffKey);
  if (stored != null) {
    return DateTime.fromMillisecondsSinceEpoch(stored, isUtc: true);
  }
  final at = now().toUtc();
  await prefs.setInt(carryOnCutoffKey, at.millisecondsSinceEpoch);
  return at;
}

/// Carries on, in the background, the video scans this device started
/// since [cutoff] and left unfinished when the app last closed (issue
/// #5334). Returns how many it queued: none when [available] says scans are
/// not carried on here (the feature off, no pack, a platform that does not
/// scan video). Media deleted since are left out; the rest keep the order
/// [unfinished] gives, oldest first.
Future<int> resumeUnfinishedScans({
  required Future<bool> Function() available,
  required int Function() databaseGeneration,
  required Future<String?> Function() deviceId,
  required Future<DateTime> Function() cutoff,
  required Future<List<String>> Function({
    required String? deviceId,
    required DateTime since,
  })
  unfinished,
  required Future<List<MediaItem>> Function(List<String> ids) mediaByIds,
  required Future<GeoPoint?> Function(MediaItem item) locationOf,
  required void Function(Iterable<CarryOnItem> items) carryOn,
}) async {
  if (!await available()) return 0;
  // Everything below is read from the logbook open now: one opened
  // meanwhile is not this one, and its own sweep follows.
  final generation = databaseGeneration();
  final ids = await unfinished(
    deviceId: await deviceId(),
    since: await cutoff(),
  );
  if (ids.isEmpty) return 0;
  final byId = {for (final item in await mediaByIds(ids)) item.id: item};
  final items = <CarryOnItem>[
    for (final id in ids)
      if (byId[id] case final item?)
        (item: item, location: await locationOf(item)),
  ];
  if (items.isEmpty || databaseGeneration() != generation) return 0;
  carryOn(items);
  return items.length;
}
