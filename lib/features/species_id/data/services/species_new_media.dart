import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// The moment from which photos and videos count as new for Home's hint
/// (issue #5127), on this device only.
class SpeciesNewMediaMark {
  SpeciesNewMediaMark(this._prefs);

  static const key = 'species_new_media_since';

  final SharedPreferences _prefs;

  /// The moment, epoch millis, or null when none was noted yet.
  int? read() {
    final value = _prefs.get(key);
    return value is int ? value : null;
  }

  Future<void> write(int millis) => _prefs.setInt(key, millis);

  /// Hides the hint until more media is added.
  Future<void> dismiss({int Function()? now}) => write((now ?? _nowMillis)());
}

int _nowMillis() => DateTime.now().millisecondsSinceEpoch;

/// The photos and videos added since [mark]'s moment that are not yet
/// checked for species, by dive, or null when there are none.
///
/// The first time it only notes the moment, so a logbook's existing media
/// is not offered as new: the logbook as a whole has its own entry point.
/// It counts with the same planner as Find species over many dives, so the
/// hint offers what that run would look at, never starts it. Only media
/// added since the moment counts: a dive's older photos never checked are
/// the logbook's, not new.
Future<SpeciesNewMedia?> findNewMedia({
  required SpeciesNewMediaMark mark,
  required Future<List<String>> Function(int addedAfter) diveIdsAddedAfter,
  required Stream<SpeciesBatchPlan> Function(
    List<String> diveIds,
    int addedAfter,
  )
  plan,
  int Function()? now,
}) async {
  final since = mark.read();
  if (since == null) {
    await mark.write((now ?? _nowMillis)());
    return null;
  }
  final diveIds = await diveIdsAddedAfter(since);
  if (diveIds.isEmpty) return null;
  SpeciesBatchPlan? whole;
  await for (final counted in plan(diveIds, since)) {
    whole = counted;
  }
  if (whole == null || whole.toLookAt == 0) return null;
  return SpeciesNewMedia(
    diveIds: [for (final d in whole.dives) d.diveId],
    items: whole.toLookAt,
  );
}
