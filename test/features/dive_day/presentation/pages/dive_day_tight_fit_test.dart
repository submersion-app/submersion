import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_dives_list.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// A page tall enough for the controls to stay put above the list, with
/// more controls than usual: the notice that dives are marked with their
/// times only, over the day's summary. Inside the app's shell a large phone
/// leaves the page about this much room (#6052).
const _tallButTight = Size(390, 700);

List<Dive> _answeredDives() => [
  for (var i = 0; i < 6; i++)
    dayDive('d$i', entry: wall(6 + i), exit: wall(6 + i, 45), rating: 3),
];

/// Ready with the day's summary, the list and the lasting notice.
Future<void> _pumpReadyWithNotice(
  WidgetTester tester, {
  String? diverId = 'a',
}) async {
  await pumpDiveDay(
    tester,
    size: _tallButTight,
    diverId: diverId,
    dives: _answeredDives(),
    geolocator: FakeDayGeolocator(serviceOn: false),
  );
  await tester.tap(_button('Start dive day'));
  await settleStep(tester);
  expect(find.textContaining('Location is off'), findsOneWidget);
}

void main() {
  testWidgets('a notice over the summary leaves the list of the day room '
      'to be read and tapped', (tester) async {
    await _pumpReadyWithNotice(tester);

    expect(tester.takeException(), isNull);
    // A row and the top of the next, not a strip a finger cannot hit.
    expect(
      tester.getSize(find.byType(DiveDayDivesList)).height,
      greaterThanOrEqualTo(96),
    );
    // The list ends where the page does.
    expect(
      tester.getBottomLeft(find.byType(DiveDayDivesList)).dy,
      _tallButTight.height,
    );
    // The big button is still where it always is.
    expect(tester.getTopLeft(_button('Start dive day')).dy, lessThan(200));
    await tester.tap(find.text('Dive 1'));
    await settleStep(tester);
    expect(find.text('How was the visibility?'), findsOneWidget);
  });

  testWidgets('with no diver chosen as well, nothing overflows and the '
      'summary can still be reached', (tester) async {
    await _pumpReadyWithNotice(tester, diverId: null);

    expect(tester.takeException(), isNull);
    expect(find.text('Choose a diver to mark dives.'), findsOneWidget);
    expect(
      tester.getSize(find.byType(DiveDayDivesList)).height,
      greaterThanOrEqualTo(96),
    );

    await tester.ensureVisible(find.text('Download from dive computer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download from dive computer'));
    await tester.pumpAndSettle();
    expect(find.text('dive computers page'), findsOneWidget);
  });
}
