import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';

import '../../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// How the Dive day page lays out its plain steps at each size (#6052).
void main() {
  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a phone on its side', const Size(844, 390), 1.0),
    ('a tablet', const Size(1024, 768), 1.0),
    ('a phone at text scale 2', const Size(390, 844), 2.0),
    ('a small phone at text scale 2', const Size(320, 568), 2.0),
  ]) {
    testWidgets('no overflow on $name, in every plain step', (tester) async {
      final dives = [
        for (var i = 0; i < 8; i++)
          dayDive('d$i', entry: wall(6 + i), exit: wall(6 + i, 45), rating: 3),
      ];
      // Ready, with the summary and the notice.
      await pumpDiveDay(
        tester,
        size: size,
        textScale: scale,
        dives: dives,
        geolocator: FakeDayGeolocator(serviceOn: false),
      );
      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await pumpDiveDay(
        tester,
        size: size,
        textScale: scale,
        recording: true,
        dives: dives,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(_button('Entered water')).height,
        greaterThanOrEqualTo(kDiveDayPrimaryMinHeight),
      );

      await tester.pumpWidget(const SizedBox());
      await pumpDiveDay(
        tester,
        size: size,
        textScale: scale,
        recording: true,
        open: dayDive('open', entry: wall(14)),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the big button is in the same place in every plain step, '
      'with or without dives', (tester) async {
    await pumpDiveDay(tester);
    final ready = tester.getTopLeft(_button('Start dive day'));
    // Under the app bar and the status line, not centred on the page.
    expect(ready.dy, lessThan(200));

    await tester.pumpWidget(const SizedBox());
    await pumpDiveDay(tester, recording: true);
    expect(tester.getTopLeft(_button('Entered water')), ready);

    await tester.pumpWidget(const SizedBox());
    await pumpDiveDay(
      tester,
      recording: true,
      dives: [dayDive('a', entry: wall(9), exit: wall(10), rating: 3)],
    );
    expect(tester.getTopLeft(_button('Entered water')), ready);

    await tester.pumpWidget(const SizedBox());
    await pumpDiveDay(
      tester,
      recording: true,
      open: dayDive('open', entry: wall(14)),
    );
    expect(tester.getTopLeft(_button('Surfaced')), ready);
    // The running time is under the button, not above it.
    expect(
      tester.getTopLeft(find.text('30:00')).dy,
      greaterThan(tester.getBottomLeft(_button('Surfaced')).dy),
    );
  });

  testWidgets('on a tall phone the primary button stays put while the '
      'list scrolls', (tester) async {
    await pumpDiveDay(
      tester,
      recording: true,
      dives: [
        for (var i = 0; i < 8; i++)
          dayDive('d$i', entry: wall(6 + i), exit: wall(6 + i, 45), rating: 3),
      ],
    );
    final before = tester.getTopLeft(_button('Entered water'));

    await tester.scrollUntilVisible(
      find.text('Dive 8'),
      200,
      scrollable: find.byType(Scrollable).last,
    );

    expect(tester.getTopLeft(_button('Entered water')), before);
  });

  testWidgets('on a tablet the content keeps a maximum width', (tester) async {
    await pumpDiveDay(tester, recording: true, size: const Size(1024, 768));

    expect(
      tester.getSize(_button('Entered water')).width,
      lessThanOrEqualTo(560),
    );
  });
}
