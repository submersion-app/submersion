import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_empty.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 300,
        height: 180,
        child: HomePanel(
          title: 'Gear service',
          icon: Icons.build_outlined,
          accentKey: HomeAccentKeys.equipment,
          semanticsValue: '',
          child: child,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('shows its icon in the accent, its text and a tonal button', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      HomePanelEmpty(
        icon: Icons.backpack_outlined,
        text: 'Add gear to track its service',
        action: HomePanelEmptyAction(label: 'Add gear', onTap: () => taps++),
      ),
    );
    expect(find.text('Add gear to track its service'), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(HomePanelEmpty)));
    final icon = tester.widget<Icon>(find.byIcon(Icons.backpack_outlined));
    expect(icon.color, homeAccent(theme, HomeAccentKeys.equipment));
    expect(find.widgetWithText(FilledButton, 'Add gear'), findsOneWidget);
    await tester.tap(find.text('Add gear'));
    expect(taps, 1);
  });

  testWidgets('without an action shows no button', (tester) async {
    await _pump(
      tester,
      const HomePanelEmpty(icon: Icons.bar_chart, text: 'No dives yet'),
    );
    expect(find.text('No dives yet'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('fits a short panel at text scale 2', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SizedBox(
              width: 200,
              height: 96,
              child: HomePanel(
                title: 'Top buddies',
                icon: Icons.people_outlined,
                accentKey: HomeAccentKeys.buddies,
                semanticsValue: '',
                fit: HomePanelFit.clip,
                child: HomePanelEmpty(
                  icon: Icons.people_outlined,
                  text: 'Buddies you dive with will show here',
                  action: HomePanelEmptyAction(
                    label: 'Add a buddy',
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
