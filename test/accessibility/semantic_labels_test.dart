import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/accessibility/semantic_helpers.dart';

void main() {
  group('SemanticWidgetExtensions', () {
    testWidgets('semanticLabel wraps with label semantics', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: const SizedBox(
              width: 24,
              height: 24,
            ).semanticLabel('5 stars'),
          ),
        ),
      );

      final semantics = tester.widgetList<Semantics>(find.byType(Semantics));
      final ours = semantics.where((s) => s.properties.label == '5 stars');
      expect(ours, hasLength(1));
    });

    testWidgets('excludeFromSemantics wraps with ExcludeSemantics', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: const Icon(Icons.circle).excludeFromSemantics()),
        ),
      );

      expect(find.byType(ExcludeSemantics), findsAtLeast(1));
    });
  });

  group('listItemLabel', () {
    test('returns title only when no subtitle or status', () {
      final label = listItemLabel(title: 'Blue Hole');
      expect(label, 'Blue Hole');
    });

    test('combines title and subtitle', () {
      final label = listItemLabel(title: 'Blue Hole', subtitle: 'Belize');
      expect(label, 'Blue Hole, Belize');
    });

    test('combines title, subtitle, and status', () {
      final label = listItemLabel(
        title: 'Blue Hole',
        subtitle: 'Belize',
        status: '32m max depth',
      );
      expect(label, 'Blue Hole, Belize, 32m max depth');
    });

    test('skips empty subtitle', () {
      final label = listItemLabel(title: 'Blue Hole', subtitle: '');
      expect(label, 'Blue Hole');
    });

    test('skips null status', () {
      final label = listItemLabel(title: 'Blue Hole', subtitle: 'Belize');
      expect(label, 'Blue Hole, Belize');
    });
  });

  group('statLabel', () {
    test('formats name and value', () {
      final label = statLabel(name: 'Total dives', value: '142');
      expect(label, 'Total dives: 142');
    });

    test('includes unit when provided', () {
      final label = statLabel(name: 'Max depth', value: '48', unit: 'm');
      expect(label, 'Max depth: 48 m');
    });

    test('omits unit when null', () {
      final label = statLabel(name: 'Dive count', value: '50');
      expect(label, 'Dive count: 50');
    });
  });
}
