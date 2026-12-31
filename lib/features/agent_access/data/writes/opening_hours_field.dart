import 'dart:convert';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/opening_hours/opening_hours_validation.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/json_object_codec.dart';

/// The `opening_hours` field of a dive site (issue #5073) or a dive center
/// (#4667).
const FieldCodec openingHoursField = JsonObjectCodec(
  shape: 'an opening hours object',
  normalize: _openingHoursJson,
  nullable: true,
);

/// An agent's opening hours object, validated and written back in the
/// stored form. Refused when any part cannot be read (rather than saved
/// without it, which would change what the place says unseen), when it is
/// not this version (a newer one is stored as sent), when a day's ranges
/// overlap (the card's editor will not save those either), or when it holds
/// nothing, since null is how hours are cleared.
Map<String, Object?> _openingHoursJson(Map<String, Object?> raw) {
  final version = raw['v'];
  if (version != null && version != 1) {
    throw FieldRefusal(
      'Opening hours are written as version 1; this is version $version.',
    );
  }
  final dropped = <String>[];
  final hours = decodeOpeningHours(jsonEncode(raw), onDrop: dropped.add);
  if (dropped.isNotEmpty) {
    throw FieldRefusal(
      'These opening hours have parts that cannot be read: '
      '${dropped.join('; ')}.',
    );
  }
  final overlapping = hours == null
      ? const <(int, int)>{}
      : invalidOpeningDays(hours);
  if (overlapping.isNotEmpty) {
    final days = [
      for (final (schedule, weekday) in overlapping)
        '${openingDayKey(weekday)} in schedule ${schedule + 1}',
    ];
    throw FieldRefusal(
      'These opening hours have ranges that overlap: ${days.join('; ')}.',
    );
  }
  final encoded = encodeOpeningHours(hours);
  if (encoded == null) {
    throw const FieldRefusal(
      'These opening hours hold nothing readable; send null to clear them.',
    );
  }
  return (jsonDecode(encoded) as Map).cast<String, Object?>();
}

/// Opening hours as sent (an object) or as parsed (its JSON text).
OpeningHours? openingHoursFromWrite(Object? raw) => switch (raw) {
  final String json => decodeOpeningHours(json),
  final Map<Object?, Object?> map => decodeOpeningHours(jsonEncode(map)),
  _ => null,
};
