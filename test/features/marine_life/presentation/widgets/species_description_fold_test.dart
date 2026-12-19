import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_description_fold.dart';

import '../../../../helpers/test_app.dart';

const _long =
    'A large parrotfish of Caribbean reefs. Males in the terminal phase are '
    'emerald green with a yellow spot at the gill cover and a yellow crescent '
    'on the tail; younger fish are mottled red and brown with white scales. '
    'It grazes algae from coral rock with a fused beak and passes the ground '
    'rock as sand. Seen from the shallows to about 50 m, most often over reef '
    'crests during the day. It sleeps wedged into the reef at night.';

Future<void> _pump(WidgetTester tester, String text) async {
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: SingleChildScrollView(
        child: SpeciesDescriptionFold(
          text: text,
          child: Text(text, key: const ValueKey('body')),
        ),
      ),
    ),
  );
}

final _toggle = find.byKey(const ValueKey('species_description_toggle'));

void main() {
  testWidgets('a short description has no button and is not cut', (
    tester,
  ) async {
    await _pump(tester, 'A small wrasse.');
    expect(_toggle, findsNothing);
    expect(find.text('A small wrasse.'), findsOneWidget);
  });

  testWidgets('a long description folds, and Show more unfolds it', (
    tester,
  ) async {
    await _pump(tester, _long);
    final whole = tester.getSize(find.byKey(const ValueKey('body'))).height;
    final folded = tester.getSize(find.byType(SpeciesDescriptionFold)).height;
    expect(find.text('Show more'), findsOneWidget);
    expect(folded, lessThan(whole));

    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(find.text('Show less'), findsOneWidget);
    expect(
      tester.getSize(find.byType(SpeciesDescriptionFold)).height,
      greaterThan(whole),
    );
  });

  testWidgets('Show less folds it again', (tester) async {
    await _pump(tester, _long);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(find.text('Show more'), findsOneWidget);
  });

  testWidgets('an empty description draws no button', (tester) async {
    await _pump(tester, '');
    expect(_toggle, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
