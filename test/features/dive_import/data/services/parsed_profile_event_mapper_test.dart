import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_import/data/services/parsed_profile_event_mapper.dart';

/// The parsed-event mapper keeps an annotation's own id and user source
/// across a UDDF backup (#4109), and still mints ids for files without them.
void main() {
  final now = DateTime(2026, 11, 1);

  List<dynamic> map(Map<String, dynamic> m) =>
      profileEventsFromParsed(diveId: 'd1', eventMaps: [m], now: now);

  test('a file without id or source still imports as before', () {
    final e = map({'eventType': 'bookmark', 'timestamp': 30}).single;
    expect(e.id, hasLength(36));
    expect(e.source, EventSource.imported);
    expect(e.eventType, ProfileEventType.bookmark);
  });

  test(
    'an annotation keeps its id, words and depth, and stays the user\'s',
    () {
      final e = map({
        'eventType': 'annotation',
        'timestamp': 600,
        'id': 'ann-1',
        'source': 'user',
        'description': 'felt sick',
        'depth': 19.6,
      }).single;
      expect(e.id, 'ann-1');
      expect(e.eventType, ProfileEventType.annotation);
      expect(e.source, EventSource.user);
      expect(e.description, 'felt sick');
      expect(e.depth, 19.6);
      expect(e.timestamp, 600);
    },
  );

  test('a computer alert with no measured value is kept (#5447)', () {
    const severities = {
      ProfileEventType.safetyStopEnd: EventSeverity.info,
      ProfileEventType.decoStopEnd: EventSeverity.info,
      ProfileEventType.ascentRateCritical: EventSeverity.alert,
      ProfileEventType.missedStop: EventSeverity.alert,
      ProfileEventType.lowGas: EventSeverity.warning,
      ProfileEventType.cnsWarning: EventSeverity.warning,
      ProfileEventType.cnsCritical: EventSeverity.alert,
      ProfileEventType.lowNoDecoTime: EventSeverity.warning,
      ProfileEventType.decompressionDive: EventSeverity.info,
    };
    for (final MapEntry(key: type, value: severity) in severities.entries) {
      final e = map({
        'eventType': type.name,
        'timestamp': 90,
        'value': 14351, // a whole number, as a parser may hand it on
        'depth': 5,
      }).single;
      expect(e.eventType, type);
      expect(e.severity, severity);
      expect(e.source, EventSource.imported);
      expect(e.value, 14351.0);
      expect(e.depth, 5.0);
    }
  });

  test('a stated severity, depth and value are kept on every type (#5447)', () {
    for (final type in ['safetyStopStart', 'decoViolation', 'ppO2High']) {
      for (final severity in EventSeverity.values) {
        final e = map({
          'eventType': type,
          'timestamp': 90,
          'severity': severity.name,
          'value': 14358.0,
          'depth': 5.2,
        }).single;
        expect(e.severity, severity, reason: type);
        expect(e.value, 14358.0, reason: type);
        expect(e.depth, 5.2, reason: type);
      }
    }
  });

  test('an unknown severity keeps the type\'s own', () {
    final e = map({
      'eventType': 'decoViolation',
      'timestamp': 90,
      'severity': 'extreme',
    }).single;
    expect(e.severity, EventSeverity.alert);
  });

  test('an annotation without an id gets a fresh one', () {
    final e = map({'eventType': 'annotation', 'timestamp': 600}).single;
    expect(e.id, hasLength(36));
    expect(e.description, '');
  });

  test('a user-authored row of any type keeps its user source', () {
    final e = map({
      'eventType': 'bookmark',
      'timestamp': 30,
      'id': 'b-1',
      'source': 'user',
    }).single;
    expect(e.source, EventSource.user);
  });

  test('any other event keeps a given id too', () {
    final e = map({'eventType': 'bookmark', 'timestamp': 30, 'id': 'b-1'});
    expect(e.single.id, 'b-1');
    expect(e.single.source, EventSource.imported);
  });
}
