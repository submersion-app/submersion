import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/presentation/widgets/return_flight_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

void main() {
  final l = AppLocalizationsEn();
  final flight = DateTime.utc(2026, 3, 8, 14, 30);

  Future<List<String>> pumpTile(
    WidgetTester tester, {
    required DateTime? flight,
    bool timeOnly = false,
  }) async {
    final calls = <String>[];
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReturnFlightTile(
              flight: flight,
              timeOnly: timeOnly,
              onTap: () => calls.add('tap'),
              onClear: () => calls.add('clear'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return calls;
  }

  testWidgets('with no flight it reads Not set and offers no clear', (
    tester,
  ) async {
    await pumpTile(tester, flight: null);
    expect(find.text(l.trips_edit_returnFlightNotSet), findsOneWidget);
    expect(find.byTooltip(l.trips_edit_returnFlightClear), findsNothing);
  });

  testWidgets('reads as the date and the time', (tester) async {
    await pumpTile(tester, flight: flight);
    expect(find.textContaining('2026'), findsOneWidget);
    expect(find.textContaining('2:30 PM'), findsOneWidget);
  });

  testWidgets('reads as the time alone where the day is known', (tester) async {
    await pumpTile(tester, flight: flight, timeOnly: true);
    expect(find.text('2:30 PM'), findsOneWidget);
    expect(find.textContaining('2026'), findsNothing);
  });

  testWidgets('the row edits and the button clears', (tester) async {
    final calls = await pumpTile(tester, flight: flight);
    await tester.tap(find.byTooltip(l.trips_edit_returnFlightClear));
    expect(calls, ['clear']);
    await tester.tap(find.text(l.trips_edit_label_returnFlight));
    expect(calls, ['clear', 'tap']);
  });
}
