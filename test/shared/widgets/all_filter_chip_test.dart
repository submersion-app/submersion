import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/all_filter_chip.dart';

Widget _host({
  required bool selected,
  required VoidCallback onClear,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: AllFilterChip(selected: selected, onClear: onClear),
    ),
  );
}

void main() {
  testWidgets('shows All, ticked when selected', (tester) async {
    await tester.pumpWidget(_host(selected: true, onClear: () {}));

    expect(find.text('All'), findsOneWidget);
    expect(tester.widget<FilterChip>(find.byType(FilterChip)).selected, isTrue);
  });

  testWidgets('tapping it while unticked calls onClear once', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(_host(selected: false, onClear: () => cleared++));

    await tester.tap(find.byType(FilterChip));
    await tester.pump();

    expect(cleared, 1);
  });

  testWidgets('tapping it while ticked does nothing', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(_host(selected: true, onClear: () => cleared++));

    await tester.tap(find.byType(FilterChip));
    await tester.pump();

    expect(cleared, 0);
  });

  testWidgets('uses the French label', (tester) async {
    await tester.pumpWidget(
      _host(selected: true, onClear: () {}, locale: const Locale('fr')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tous'), findsOneWidget);
  });
}
