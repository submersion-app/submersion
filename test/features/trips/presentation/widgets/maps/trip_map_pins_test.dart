import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeData(colorSchemeSeed: Colors.blue),
    home: Scaffold(body: Center(child: child)),
  ),
);

BoxDecoration _decorationOf(WidgetTester tester, Key key) =>
    tester.widget<Container>(find.byKey(key)).decoration! as BoxDecoration;

/// The dots and badge every trip map shares (issue #5886).
void main() {
  testWidgets('an ended trip\'s dot is primary with no glyph', (tester) async {
    await _pump(
      tester,
      const TripMapDot(upcoming: false, glyph: Icons.sailing),
    );
    final scheme = Theme.of(
      tester.element(find.byType(TripMapDot)),
    ).colorScheme;

    expect(_decorationOf(tester, TripMapDot.dotKey).color, scheme.primary);
    expect(find.byIcon(Icons.sailing), findsNothing);
  });

  testWidgets('an upcoming dot is tertiary and carries its glyph', (
    tester,
  ) async {
    await _pump(tester, const TripMapDot(upcoming: true, glyph: Icons.sailing));
    final scheme = Theme.of(
      tester.element(find.byType(TripMapDot)),
    ).colorScheme;

    expect(_decorationOf(tester, TripMapDot.dotKey).color, scheme.tertiary);
    expect(find.byIcon(Icons.sailing), findsOneWidget);
  });

  testWidgets('an emphasized dot is larger, with a second ring', (
    tester,
  ) async {
    await _pump(tester, const TripMapDot(upcoming: false, size: 20));
    final plain = tester.getSize(find.byKey(TripMapDot.dotKey));
    await _pump(
      tester,
      const TripMapDot(upcoming: false, size: 20, emphasized: true),
    );
    final emphasized = tester.getSize(find.byKey(TripMapDot.dotKey));

    expect(emphasized.width, greaterThan(plain.width));
    expect(find.byKey(TripMapDot.ringKey), findsOneWidget);
  });

  testWidgets('the badge shows its count on its child', (tester) async {
    await _pump(
      tester,
      const TripMapCountBadge(count: 12, child: TripMapDot(upcoming: false)),
    );

    expect(find.text('12'), findsOneWidget);
    expect(find.byType(TripMapDot), findsOneWidget);
  });
}
