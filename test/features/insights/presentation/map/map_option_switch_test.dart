import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';

import '../../../../helpers/test_app.dart';

void main() {
  testWidgets('an option switch shows its label and reports a change', (
    tester,
  ) async {
    bool? changed;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => mapOptionSwitch(
            context,
            key: const ValueKey('opt'),
            label: 'Distance rings',
            value: true,
            onChanged: (v) => changed = v,
          ),
        ),
      ),
    );
    expect(find.text('Distance rings'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('opt'))).value,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('opt')));
    expect(changed, isFalse);
  });
}
