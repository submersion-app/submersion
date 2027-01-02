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

  testWidgets('its switch lines up with the layer switch above it, in '
      'either reading direction', (tester) async {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      await tester.pumpWidget(
        testApp(
          locale: locale,
          child: Builder(
            builder: (context) => Column(
              children: [
                // As the layers panel builds a layer's own row.
                SwitchListTile(
                  key: const ValueKey('layer'),
                  title: const Text('Emergency chambers'),
                  value: true,
                  onChanged: (_) {},
                ),
                mapOptionSwitch(
                  context,
                  key: const ValueKey('opt'),
                  label: 'Distance rings',
                  value: true,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      Rect switchOf(String key) => tester.getRect(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Switch),
        ),
      );
      expect(switchOf('opt').left, switchOf('layer').left, reason: '$locale');
      expect(switchOf('opt').right, switchOf('layer').right, reason: '$locale');
    }
  });
}
