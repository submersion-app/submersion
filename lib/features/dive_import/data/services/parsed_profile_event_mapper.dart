import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';

const _uuid = Uuid();

/// Converts the `events` maps a file parser emits into [ProfileEvent]s.
///
/// Shared by the first import (`UddfEntityImporter`) and the resync writer
/// (`DiveReimportService`), which must persist the same events from the same
/// file: a second conversion would let the two drift apart, and a resync that
/// interpreted the events differently from the import it replays is a
/// regression the diver sees as events changing type.
///
/// Malformed or unknown entries are skipped rather than raising: parsers gain
/// event types over time, and partial events are forward-compatibility noise.
/// [onSkipped] receives a line for each, for callers that log.
List<ProfileEvent> profileEventsFromParsed({
  required String diveId,
  required Iterable<Map<String, dynamic>> eventMaps,
  required DateTime now,
  void Function(String message)? onSkipped,
}) {
  final events = <ProfileEvent>[];
  for (final m in eventMaps) {
    // A row the diver authored (source user in a backup of this log) stays
    // the diver's, whatever its type, so a resync keeps it (#4109).
    final userAuthored = m['source'] == EventSource.user.name;
    // The computer that logged it, when the caller resolved one (a backup's
    // event names its computer by a <source> ordinal); none otherwise.
    final computerId = m['computerId'];
    // What the map states of the event itself: a backup's row and a FIT alert
    // name all three, and the factories below would put a fixed severity, a
    // 0 m depth or no value in their place (issue #5447).
    final severity = EventSeverity.values.asNameMap()[m['severity']];
    final depth = m['depth'];
    final rawValue = m['value'];
    final value = rawValue is num ? rawValue.toDouble() : null;
    void add(ProfileEvent e) {
      final logged = e.copyWith(
        computerId: computerId is String && computerId.isNotEmpty
            ? computerId
            : null,
        severity: severity,
        depth: depth is num ? depth.toDouble() : null,
        value: value,
      );
      events.add(
        userAuthored ? logged.copyWith(source: EventSource.user) : logged,
      );
    }

    final eventTypeStr = m['eventType'] as String?;
    if (eventTypeStr == null || eventTypeStr.isEmpty) continue;
    final timestamp = m['timestamp'] as int?;
    if (timestamp == null) continue;
    final description = m['description'] as String?;
    // A file written by this app carries each row's id (#4109); any other
    // file gets a fresh one.
    final givenId = m['id'];
    final id = givenId is String && givenId.isNotEmpty ? givenId : _uuid.v4();
    switch (eventTypeStr) {
      case 'annotation':
        add(
          ProfileEvent.annotation(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            depth: depth is num ? depth.toDouble() : null,
            words: description ?? '',
            createdAt: now,
          ),
        );
        break;

      case 'setpointChange':
        if (value == null) continue;
        add(
          ProfileEvent.setpointChange(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            setpoint: value,
            createdAt: now,
          ),
        );
        break;

      case 'bookmark':
        add(
          ProfileEvent.bookmark(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            note: description,
            createdAt: now,
            // override the `user` factory default
            source: EventSource.imported,
          ),
        );
        break;

      case 'safetyStopStart':
        add(
          ProfileEvent.safetyStop(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            // The parser does not emit depth on event elements; the same
            // placeholder is used across the safety/deco/ascent cases.
            depth: 0.0,
            createdAt: now,
            isStart: true,
            // override the `computed` factory default
            source: EventSource.imported,
          ),
        );
        break;

      case 'decoStopStart':
        add(
          ProfileEvent.decoStop(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            depth: 0.0,
            createdAt: now,
          ),
        );
        break;

      case 'decoViolation':
        add(
          ProfileEvent.decoViolation(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            value: value,
            createdAt: now,
          ),
        );
        break;

      case 'ascentRateWarning':
        if (value == null) {
          onSkipped?.call(
            'Skipping ascentRateWarning event with missing value',
          );
          continue;
        }
        add(
          ProfileEvent.ascentRateWarning(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            depth: 0.0,
            rate: value,
            createdAt: now,
            source: EventSource.imported,
          ),
        );
        break;

      case 'ppO2High':
        if (value == null) {
          onSkipped?.call('Skipping ppO2High event with missing value');
          continue;
        }
        add(
          ProfileEvent.ppO2High(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            value: value,
            createdAt: now,
          ),
        );
        break;

      case 'ppO2Low':
        if (value == null) {
          onSkipped?.call('Skipping ppO2Low event with missing value');
          continue;
        }
        add(
          ProfileEvent.ppO2Low(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            value: value,
            createdAt: now,
          ),
        );
        break;

      // A computer's own alerts that carry no measured value: a FIT file's
      // (issue #5447), and a backup's of a dive imported from a cloud
      // account. `value` may hold the computer's own code for the alert.
      case 'safetyStopEnd':
      case 'decoStopEnd':
      case 'ascentRateCritical':
      case 'missedStop':
      case 'lowGas':
      case 'cnsWarning':
      case 'cnsCritical':
      case 'lowNoDecoTime':
      case 'decompressionDive':
        final type = ProfileEventType.values.byName(eventTypeStr);
        add(
          ProfileEvent(
            id: id,
            diveId: diveId,
            timestamp: timestamp,
            eventType: type,
            severity: EventSeverity.values.byName(type.defaultSeverity),
            description: description,
            createdAt: now,
          ),
        );
        break;

      default:
        onSkipped?.call(
          'Skipping unknown profile event type from parser: $eventTypeStr',
        );
        break;
    }
  }
  return events;
}
