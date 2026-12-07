import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

// The rules a dive's number, times, visibility and swell follow when an agent
// writes them, as the dive editor applies them (issue #4294). Each takes a
// change's parsed fields as `values` and the dive as stored as `document`,
// null for a create. Times are wall clocks stamped UTC.

/// The keys of a measured visibility: one distance, or a range of two ends.
const measuredVisibilityKeys = [
  'visibility_m',
  'visibility_min_m',
  'visibility_max_m',
];

const _rangeKeys = ['visibility_min_m', 'visibility_max_m'];

/// What an agent is told about writing dives: the rules below, in words.
const diveWritesNote =
    'buddy_roles names every buddy on the dive, each with its role ids '
    '(an empty list is Buddy), and replaces the list; buddies adds or '
    'removes buddies as Buddy. A dive put on a trip, or moved to another '
    'day on one, stretches the trip to cover it. center links the dive to '
    'a dive center, read as dive_center; dive_operator stays free text. A '
    'dive with an exit_time has the runtime its timestamps give: setting '
    'exit_time sets runtime_s, and a runtime_s that disagrees with the exit '
    'is refused. bottom_time_s stands alone. surface_interval_s reads as '
    'the stored interval, else '
    'the gap from the previous dive\'s exit, as the app shows it; a write '
    'stores it, and null clears it back to that gap. A dive holds one '
    'visibility: a band (visibility), a measurement (visibility_m) or a '
    'range (visibility_min_m, '
    'visibility_max_m, either end open), and setting one clears the '
    'others. Swell is a swell_height_m or a range (swell_min_m, '
    'swell_max_m), one clearing the other. A create without dive_number '
    'takes the next free number. '
    'media_time_offset_s is the seconds added to each photo\'s capture '
    'time before it is placed on the dive: negative when the camera\'s '
    'clock ran ahead of the dive computer, 0 for none. Media pinned with '
    'manual_elapsed_s stays where it was pinned.';

/// The longest a dive may last from entry to exit.
const maxDiveSpan = Duration(hours: 24);

/// A planned dive never holds a number, as the editor saves one.
PlanBlock? diveNumberProblem(
  Map<String, Object?> values,
  Map<String, Object?>? document,
) {
  if (values['dive_number'] == null || document?['is_planned'] != true) {
    return null;
  }
  return const PlanBlock(
    BlockReason.notPermitted,
    'dive_number: a planned dive holds no number. It takes one when it is '
    'logged as a dive.',
  );
}

/// The entry and exit a change leaves, once a moved date_time has shifted
/// the stored exit with it and a named exit has replaced it.
({DateTime entry, DateTime? exit}) diveTimesAfter(
  Map<String, Object?> values,
  Map<String, Object?>? document,
) {
  if (document == null) {
    return (
      entry: values['date_time']! as DateTime,
      exit: values['exit_time'] as DateTime?,
    );
  }
  final stored = DateTime.parse(
    (document['entry_time'] ?? document['date_time'])! as String,
  );
  final offset = switch (values['date_time']) {
    final DateTime moved => moved.difference(
      DateTime.parse(document['date_time']! as String),
    ),
    _ => Duration.zero,
  };
  final exit = values.containsKey('exit_time')
      ? values['exit_time'] as DateTime?
      : switch (document['exit_time']) {
          final String clock => DateTime.parse(clock).add(offset),
          _ => null,
        };
  return (entry: stored.add(offset), exit: exit);
}

/// The runtime, in seconds, that an exit at [exit] gives a dive entered at
/// [entry].
int runtimeBetween(DateTime entry, DateTime exit) =>
    exit.difference(entry).inSeconds;

/// The runtime a named exit sets, when the change does not name one itself:
/// total dive time follows the timestamps, as the editor saves it.
int? runtimeFromExit(
  Map<String, Object?> values,
  Map<String, Object?>? document,
) {
  if (values['exit_time'] == null || values.containsKey('runtime_s')) {
    return null;
  }
  final times = diveTimesAfter(values, document);
  return runtimeBetween(times.entry, times.exit!);
}

/// A named exit must follow the entry within a day, and a dive with an exit
/// holds the runtime its timestamps give, so a runtime that disagrees is
/// refused rather than dropped as the editor drops it.
PlanBlock? diveTimesProblem(
  Map<String, Object?> values,
  Map<String, Object?>? document,
) {
  final times = diveTimesAfter(values, document);
  final exit = times.exit;
  if (values['exit_time'] != null && exit != null) {
    final span = exit.difference(times.entry);
    if (span <= Duration.zero) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'exit_time must be after the entry.',
      );
    }
    if (span > maxDiveSpan) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'exit_time is more than 24 hours after the entry.',
      );
    }
  }
  if (!values.containsKey('runtime_s') || exit == null) return null;
  final runtime = runtimeBetween(times.entry, exit);
  if (values['runtime_s'] == runtime) return null;
  return PlanBlock(
    BlockReason.invalidValue,
    'runtime_s follows the exit: with this exit_time the runtime is '
    '$runtime s. Change exit_time, or clear it, in the same change instead.',
  );
}

/// The visibility shapes [values] name with a value.
List<String> _shapesNamed(Map<String, Object?> values) => [
  if (values['visibility'] != null) 'visibility',
  if (values['visibility_m'] != null) 'visibility_m',
  if (_rangeKeys.any((key) => values[key] != null)) 'range',
];

/// The visibility fields a change clears so the dive keeps one shape: a
/// band, a measurement or a range each clears the others.
Set<String> visibilityCleared(Map<String, Object?> values) =>
    switch (_shapesNamed(values)) {
      ['visibility'] => {...measuredVisibilityKeys},
      ['visibility_m'] => {'visibility', ..._rangeKeys},
      ['range'] => {'visibility', 'visibility_m'},
      _ => const {},
    };

/// A dive holds one visibility shape, and a range end joins the other end as
/// stored, so the two must still make a range.
PlanBlock? visibilityProblem(
  Map<String, Object?> values,
  Map<String, Object?>? document,
) {
  if (_shapesNamed(values).length > 1) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'A dive holds one visibility: a band (visibility), a measurement '
      '(visibility_m) or a range (visibility_min_m, visibility_max_m). '
      'Send one of them.',
    );
  }
  if (!_rangeKeys.any(values.containsKey)) return null;
  double? end(String key) =>
      (values.containsKey(key) ? values[key] : document?[key]) as double?;
  final min = end('visibility_min_m');
  final max = end('visibility_max_m');
  if (min == null && max == null) return null;
  if (VisibilityRange.tryParse(min, max) != null) return null;
  return PlanBlock(
    BlockReason.invalidValue,
    'This change leaves visibility_min_m at $min and visibility_max_m at '
    '$max, and the low end must be below the high end. Set or clear the '
    'other end in the same change.',
  );
}

/// The keys of a dive's swell: one height, or a range of two ends (issue
/// #5197).
const swellKeys = ['swell_height_m', 'swell_min_m', 'swell_max_m'];

const _swellRangeKeys = ['swell_min_m', 'swell_max_m'];

/// The swell shapes [values] name with a value.
List<String> _swellShapesNamed(Map<String, Object?> values) => [
  if (values['swell_height_m'] != null) 'height',
  if (_swellRangeKeys.any((key) => values[key] != null)) 'range',
];

/// The visibility and swell fields a change clears so the dive keeps one
/// shape of each: a height clears a range and a range clears a height.
Set<String> shapesCleared(Map<String, Object?> values) => {
  ...visibilityCleared(values),
  ...switch (_swellShapesNamed(values)) {
    ['height'] => _swellRangeKeys,
    ['range'] => const ['swell_height_m'],
    _ => const <String>[],
  },
};

/// The visibility rules, then the same rules for swell: one shape, and a
/// range end joins the other end as stored, so the two must make a range.
PlanBlock? shapesProblem(
  Map<String, Object?> values,
  Map<String, Object?>? document,
) {
  final visibility = visibilityProblem(values, document);
  if (visibility != null) return visibility;
  if (_swellShapesNamed(values).length > 1) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'A dive holds one swell: a height (swell_height_m) or a range '
      '(swell_min_m, swell_max_m). Send one of them.',
    );
  }
  if (!_swellRangeKeys.any(values.containsKey)) return null;
  double? end(String key) =>
      (values.containsKey(key) ? values[key] : document?[key]) as double?;
  final min = end('swell_min_m');
  final max = end('swell_max_m');
  if (min == null && max == null) return null;
  if (MetreRange.tryParse(min, max) != null) return null;
  return PlanBlock(
    BlockReason.invalidValue,
    'This change leaves swell_min_m at $min and swell_max_m at $max, and the '
    'low end must be below the high end. Set or clear the other end in the '
    'same change.',
  );
}
