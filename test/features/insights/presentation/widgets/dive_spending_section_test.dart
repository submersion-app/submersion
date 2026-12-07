import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/insights/presentation/providers/dive_spending_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/dive_spending_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

void main() {
  final l = AppLocalizationsEn();

  Future<void> pump(
    WidgetTester tester,
    DiveSpending spending, {
    Future<List<DiveCenter>>? centers,
  }) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          diveSpendingProvider.overrideWith((ref) async => spending),
          allDiveCentersProvider.overrideWith(
            (ref) => centers ?? Future.value(const <DiveCenter>[]),
          ),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: DiveSpendingSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('no costs shows the empty state', (tester) async {
    await pump(tester, const DiveSpending(byCurrency: []));
    expect(find.text(l.insights_spending_empty), findsOneWidget);
    expect(find.byKey(const ValueKey('spending-currency')), findsNothing);
  });

  testWidgets('two currencies offer a choice, the larger shown first', (
    tester,
  ) async {
    await pump(
      tester,
      const DiveSpending(
        byCurrency: [
          CurrencySpending(
            currency: 'EUR',
            total: 495,
            perDive: 45,
            byYear: [(2025, 100), (2026, 395)],
            byCenter: [(null, 495)],
          ),
          CurrencySpending(
            currency: 'THB',
            total: 90,
            perDive: null,
            byYear: [(2026, 90)],
            byCenter: [],
          ),
        ],
      ),
    );
    expect(find.byKey(const ValueKey('spending-currency')), findsOneWidget);
    expect(find.text('€495.00'), findsWidgets);
    expect(find.text('€45.00'), findsOneWidget);
    expect(find.text(l.insights_spending_noCenter), findsOneWidget);
  });

  testWidgets('centres still loading are not named as no centre', (
    tester,
  ) async {
    await pump(
      tester,
      const DiveSpending(
        byCurrency: [
          CurrencySpending(
            currency: 'EUR',
            total: 300,
            perDive: null,
            byYear: [(2026, 300)],
            byCenter: [('c1', 200), ('c2', 100)],
          ),
        ],
      ),
      centers: Completer<List<DiveCenter>>().future,
    );
    expect(find.text('€300.00'), findsOneWidget);
    expect(find.text(l.insights_spending_noCenter), findsNothing);
  });
}
