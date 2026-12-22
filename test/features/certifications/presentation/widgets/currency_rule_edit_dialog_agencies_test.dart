import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/entities/currency_rule.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/certifications/presentation/widgets/currency_rule_edit_dialog.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The rule editor's agency chips (issue #1648): the agencies the diver
/// holds and those the rule names, then an Add agency chip that opens the
/// agency picker, instead of one chip for each of about 80 agencies.
void main() {
  final t0 = DateTime(2026);

  Certification cert(String id, String agency) => Certification(
    id: id,
    name: '',
    agency: agency,
    createdAt: t0,
    updatedAt: t0,
  );

  CurrencyRule? saved;

  Future<void> pump(WidgetTester tester, {CurrencyRule? editing}) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    saved = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          certificationMetadataProvider.overrideWith(
            (ref) async => [cert('c1', 'padi'), cert('c2', 'vdst')],
          ),
          certificationCatalogSyncProvider.overrideWithValue(
            CertificationCatalog.builtInOnly,
          ),
          diveTypesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => saved = await showCurrencyRuleEditDialog(
                  context,
                  editing: editing,
                  diverId: 'me',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder chip(CertificationAgency a) =>
      find.byKey(ValueKey('rule-agency-${a.name}'));

  bool selected(WidgetTester tester, CertificationAgency a) =>
      tester.widget<FilterChip>(chip(a)).selected;

  testWidgets('offers the held agencies and an Add agency chip', (
    tester,
  ) async {
    await pump(tester);
    expect(chip(CertificationAgency.padi), findsOneWidget);
    expect(chip(CertificationAgency.vdst), findsOneWidget);
    expect(chip(CertificationAgency.naui), findsNothing);
    expect(find.byKey(const ValueKey('rule-agency-add')), findsOneWidget);
  });

  testWidgets('a rule keeps showing an agency the diver does not hold', (
    tester,
  ) async {
    final rule = CurrencyRule(
      id: 'r1',
      name: 'Tech',
      clockKind: CurrencyClockKind.activity,
      agencies: const [CertificationAgency.utd],
      lapseDays: 365,
      leadDays: 30,
      createdAt: t0,
      updatedAt: t0,
    );
    await pump(tester, editing: rule);
    expect(chip(CertificationAgency.utd), findsOneWidget);
    expect(selected(tester, CertificationAgency.utd), isTrue);
    expect(selected(tester, CertificationAgency.padi), isFalse);
  });

  testWidgets('an agency added through the picker joins the chips selected', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(chip(CertificationAgency.padi));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rule-agency-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agency-picker-search')),
      'nob',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agency-picker-row-nob')));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(selected(tester, CertificationAgency.nob), isTrue);
    expect(selected(tester, CertificationAgency.padi), isTrue);

    await tester.enterText(find.byType(TextFormField).first, 'Mine');
    await tester.enterText(find.byType(TextFormField).at(1), '365');
    await tester.enterText(find.byType(TextFormField).at(2), '30');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved?.agencies, [
      CertificationAgency.padi,
      CertificationAgency.nob,
    ]);
  });
}
