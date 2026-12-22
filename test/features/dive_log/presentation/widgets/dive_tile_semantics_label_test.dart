import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/presentation/widgets/unfilled_dive_chip.dart';

import '../../../../helpers/test_app.dart';

/// A named dive's screen-reader label leads with its name, as the card now
/// does (issue #5470); an unnamed dive's label is unchanged.
void main() {
  Future<BuildContext> pumpContext(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    late BuildContext captured;
    await tester.pumpWidget(
      testApp(
        locale: locale,
        child: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    );
    return captured;
  }

  testWidgets('a named dive leads with its name', (tester) async {
    final context = await pumpContext(tester);
    expect(
      diveTileSemanticsLabel(
        context,
        null,
        29,
        'San Francisco Wall',
        diveName: 'Deep Dive #3',
      ),
      'Deep Dive #3, Dive 29 at San Francisco Wall',
    );
  });

  testWidgets('a named dive keeps the country after the site', (tester) async {
    final context = await pumpContext(tester);
    expect(
      diveTileSemanticsLabel(
        context,
        null,
        29,
        'San Francisco Wall',
        country: 'Mexico',
        diveName: 'Deep Dive #3',
      ),
      'Deep Dive #3, Dive 29 at San Francisco Wall, Mexico',
    );
  });

  testWidgets('a named planned dive keeps the planned wording', (tester) async {
    final context = await pumpContext(tester);
    expect(
      diveTileSemanticsLabel(
        context,
        UnfilledDiveState.planned,
        29,
        'San Francisco Wall',
        diveName: 'Deep Dive #3',
      ),
      'Deep Dive #3, Planned dive at San Francisco Wall',
    );
  });

  testWidgets('an unnamed dive is labelled as before', (tester) async {
    final context = await pumpContext(tester);
    expect(
      diveTileSemanticsLabel(context, null, 29, 'San Francisco Wall'),
      'Dive 29 at San Francisco Wall',
    );
  });

  testWidgets('Arabic joins the name with its own comma', (tester) async {
    final context = await pumpContext(tester, locale: const Locale('ar'));
    expect(
      diveTileSemanticsLabel(context, null, 29, 'Reef', diveName: 'Deep'),
      startsWith('Deep، '),
    );
  });
}
