import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';

/// A note on a dive plan's profile (issue #3533).
void main() {
  const note = PlanAnnotation(
    id: 'a1',
    runtimeSeconds: 600,
    depthMeters: 21.5,
    tag: 'First T',
    icon: PlanAnnotationIcon.junction,
    description: 'Jump left, then the gold line',
  );

  group('JSON', () {
    test('round-trips every field', () {
      final decoded = decodePlanAnnotations(encodePlanAnnotations([note]));
      expect(decoded, [note]);
    });

    test('an empty list stores as null and reads back empty', () {
      expect(encodePlanAnnotations(const []), isNull);
      expect(decodePlanAnnotations(null), isEmpty);
      expect(decodePlanAnnotations(''), isEmpty);
    });

    test('a note without icon or description omits them', () {
      const plain = PlanAnnotation(
        id: 'a2',
        runtimeSeconds: 0,
        depthMeters: 0,
        tag: 'Go',
      );
      final json = encodePlanAnnotations([plain])!;
      expect(json, isNot(contains('icon')));
      expect(json, isNot(contains('text')));
      expect(decodePlanAnnotations(json), [plain]);
    });

    test('an unknown icon reads as none', () {
      final json = jsonEncode([
        {'id': 'a', 't': 60, 'd': 6, 'tag': 'x', 'icon': 'fromTheFuture'},
      ]);
      expect(decodePlanAnnotations(json).single.icon, isNull);
    });

    test('entries it cannot read are skipped, not fatal', () {
      final json = jsonEncode([
        {'id': 'ok', 't': 60, 'd': 6, 'tag': 'kept'},
        {'id': 'no-tag', 't': 60, 'd': 6},
        {'id': 'bad-time', 't': 'soon', 'd': 6, 'tag': 'x'},
        'not a map',
        {'id': 'neg', 't': -5, 'd': -2, 'tag': 'clamped'},
      ]);
      final decoded = decodePlanAnnotations(json);
      expect(decoded.map((a) => a.id), ['neg', 'ok']);
      final clamped = decoded.first;
      expect(clamped.runtimeSeconds, 0);
      expect(clamped.depthMeters, 0);
    });

    test('a value that is not a list reads as none', () {
      expect(decodePlanAnnotations('{"id": "a"}'), isEmpty);
      expect(decodePlanAnnotations('not json'), isEmpty);
    });

    test('decoded notes come back in runtime order', () {
      final json = jsonEncode([
        {'id': 'b', 't': 900, 'd': 6, 'tag': 'late'},
        {'id': 'a', 't': 60, 'd': 6, 'tag': 'early'},
      ]);
      expect(decodePlanAnnotations(json).map((a) => a.id), ['a', 'b']);
    });
  });

  group('sortedAnnotations', () {
    test('orders by runtime, then depth, then id', () {
      const a = PlanAnnotation(
        id: 'b',
        runtimeSeconds: 60,
        depthMeters: 10,
        tag: 'x',
      );
      const b = PlanAnnotation(
        id: 'a',
        runtimeSeconds: 60,
        depthMeters: 10,
        tag: 'y',
      );
      const c = PlanAnnotation(
        id: 'c',
        runtimeSeconds: 30,
        depthMeters: 20,
        tag: 'z',
      );
      expect(sortedAnnotations([a, b, c]).map((n) => n.id), ['c', 'a', 'b']);
    });
  });

  test('copyWith changes only what it is given and can clear the icon', () {
    final moved = note.copyWith(runtimeSeconds: 720, depthMeters: 30);
    expect(moved.runtimeSeconds, 720);
    expect(moved.depthMeters, 30);
    expect(moved.tag, note.tag);
    expect(moved.icon, note.icon);
    expect(note.copyWith(clearIcon: true).icon, isNull);
  });

  test('the tag limit is 24 characters', () {
    expect(PlanAnnotation.maxTagLength, 24);
  });
}
