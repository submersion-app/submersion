import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/services/assembly_totals.dart';
import 'package:submersion/features/equipment/presentation/providers/assembly_totals_provider.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_totals_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

/// A total that counts an estimated part reads "about" (issue #5145).
void main() {
  final l = AppLocalizationsEn();
  Future<void> pump(
    WidgetTester tester,
    AssemblyTotals totals, {
    WeightUnit unit = WeightUnit.kilograms,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(AppSettings(weightUnit: unit)),
          ),
          assemblyTotalsProvider('harness').overrideWith((ref) async => totals),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AssemblyTotalsSection(assemblyId: 'harness')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a total with an estimated part reads about', (tester) async {
    await pump(
      tester,
      const AssemblyTotals(
        partCount: 2,
        buoyancy: (kg: -0.5, parts: 2),
        dryWeight: (kg: 0.6, parts: 2),
        buoyancyEstimated: 1,
      ),
    );
    expect(find.text(l.equipment_estimate_about('-0.5 kg')), findsOneWidget);
    expect(find.text('0.6 kg'), findsOneWidget);
  });
}
