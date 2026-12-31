import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';

const _childKey = Key('child');

Widget _host({
  required bool show,
  bool accentOn = true,
  bool onFill = false,
  TextDirection direction = TextDirection.ltr,
}) {
  return ProviderScope(
    overrides: [accentListIconsProvider.overrideWithValue(accentOn)],
    child: MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        extensions: const [FeatureAccentColors.light],
      ),
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 300,
              child: UpcomingTripStripe(
                show: show,
                onFill: onFill,
                child: Container(
                  key: _childKey,
                  height: 72,
                  alignment: Alignment.center,
                  child: const Text('Red Sea'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Color _stripeColor(WidgetTester tester) =>
    tester.widget<ColoredBox>(find.byKey(upcomingTripStripeKey)).color;

void main() {
  testWidgets('draws nothing when the trip is not upcoming', (tester) async {
    await tester.pumpWidget(_host(show: false));

    expect(find.byKey(upcomingTripStripeKey), findsNothing);
    expect(find.text('Red Sea'), findsOneWidget);
  });

  testWidgets('runs the full height of the start edge', (tester) async {
    await tester.pumpWidget(_host(show: true));

    final stripe = tester.getRect(find.byKey(upcomingTripStripeKey));
    final child = tester.getRect(find.byKey(_childKey));
    expect(stripe.width, 4);
    expect(stripe.height, child.height);
    expect(stripe.left, child.left);
    expect(stripe.top, child.top);
  });

  testWidgets('sits on the right edge in a right-to-left locale', (
    tester,
  ) async {
    await tester.pumpWidget(_host(show: true, direction: TextDirection.rtl));

    final stripe = tester.getRect(find.byKey(upcomingTripStripeKey));
    final child = tester.getRect(find.byKey(_childKey));
    expect(stripe.right, child.right);
  });

  testWidgets('wears the trips accent when list accents are on', (
    tester,
  ) async {
    await tester.pumpWidget(_host(show: true));

    expect(_stripeColor(tester), FeatureAccentColors.light.of('trips'));
  });

  testWidgets('falls back to the primary colour when list accents are off', (
    tester,
  ) async {
    await tester.pumpWidget(_host(show: true, accentOn: false));

    final primary = Theme.of(
      tester.element(find.byKey(_childKey)),
    ).colorScheme.primary;
    expect(_stripeColor(tester), primary);
  });

  testWidgets('wears the primary colour on a filled row, accents on or not', (
    tester,
  ) async {
    // A table's selected row is filled with primaryContainer, against which
    // the trips accent drops below 3:1 on some dark presets (#5384).
    await tester.pumpWidget(_host(show: true, onFill: true));

    final primary = Theme.of(
      tester.element(find.byKey(_childKey)),
    ).colorScheme.primary;
    expect(_stripeColor(tester), primary);
  });

  testWidgets('adds nothing for assistive tech', (tester) async {
    await tester.pumpWidget(_host(show: true));

    expect(
      find.ancestor(
        of: find.byKey(upcomingTripStripeKey),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
  });

  testWidgets('keeps the constraints its child had', (tester) async {
    // A child that sizes to its content must still fill a tight parent once
    // wrapped, as it did unwrapped (StackFit.passthrough).
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accentListIconsProvider.overrideWithValue(true)],
        child: const MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 72,
              child: UpcomingTripStripe(
                show: true,
                child: Text('Red Sea', key: _childKey),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(_childKey)), const Size(300, 72));
  });

  testWidgets('lets a tap on the stripe reach the row', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accentListIconsProvider.overrideWithValue(true)],
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 72,
                child: UpcomingTripStripe(
                  show: true,
                  child: InkWell(
                    key: _childKey,
                    onTap: () => taps++,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final stripe = tester.getRect(find.byKey(upcomingTripStripeKey));
    await tester.tapAt(stripe.center);
    expect(taps, 1);
  });
}
