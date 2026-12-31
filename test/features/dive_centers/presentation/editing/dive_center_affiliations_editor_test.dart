import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_affiliations_editor.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The affiliations of a dive center and the number each agency gives it
/// (issue #5661).
void main() {
  final l = AppLocalizationsEn();
  const more = ValueKey('dive-center-edit-more-agencies');

  CustomCertificationAgency custom(String id, String name) =>
      CustomCertificationAgency(
        id: id,
        diverId: 'a',
        name: name,
        colorArgb: 0xFF3B82F6,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  Future<EditSession<DiveCenter>> pump(
    WidgetTester tester, {
    List<String> affiliations = const [],
    Map<String, String> numbers = const {},
    double width = 700,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(
      DiveCenter(
        id: 'dc1',
        name: 'Reef Divers',
        affiliations: affiliations,
        affiliationNumbers: numbers,
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...await getBaseOverrides(),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'a'),
          certificationCatalogSyncProvider.overrideWithValue(
            CertificationCatalog(
              agencies: [custom('reef', 'Reef,  Inc')],
              levels: const [],
              viewerDiverId: 'a',
            ),
          ),
        ],
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: DiveCenterAffiliationsEditor(session: session),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Finder chip(String name) => find.widgetWithText(FilterChip, name);
  Finder number(String name) =>
      find.byKey(ValueKey('dive-center-edit-affiliation-number-$name'));
  List<String> chips(WidgetTester tester) => [
    for (final c in tester.widgetList<FilterChip>(find.byType(FilterChip)))
      (c.label as Text).data!,
  ];

  /// Opens the picker and searches it, so the row wanted is on screen.
  Future<void> search(WidgetTester tester, String query) async {
    await tester.tap(find.byKey(more));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, query);
    await tester.pumpAndSettle();
  }

  testWidgets('the usual agencies come first, then any other one chosen', (
    tester,
  ) async {
    final session = await pump(tester, affiliations: ['TDI', 'PADI']);

    expect(chips(tester), [...diveCenterAffiliationChoices, 'TDI']);
    expect(tester.widget<FilterChip>(chip('TDI')).selected, isTrue);

    await tester.tap(chip('TDI'));
    await tester.pumpAndSettle();
    expect(session.working.affiliations, ['PADI']);
    expect(chips(tester), diveCenterAffiliationChoices);
  });

  testWidgets('a number being typed stays when a sync drops its agency', (
    tester,
  ) async {
    final session = await pump(tester, affiliations: ['SSI']);
    await tester.enterText(number('SSI'), '810100');
    session.rebase(session.stored.copyWith(affiliations: const []));
    await tester.pumpAndSettle();

    expect(tester.widget<FilterChip>(chip('SSI')).selected, isTrue);
    expect(tester.widget<TextField>(number('SSI')).controller!.text, '810100');

    // Choosing another agency keeps it, and dropping it still works.
    await tester.tap(chip('PADI'));
    await tester.pumpAndSettle();
    expect(session.working.affiliations, ['SSI', 'PADI']);
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    expect(session.working.affiliations, ['PADI']);
    expect(session.working.affiliationNumbers, isEmpty);
  });

  testWidgets('a chosen agency takes a number', (tester) async {
    final session = await pump(tester);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    expect(
      find.text(l.diveCenters_field_affiliationNumber('SSI')),
      findsOneWidget,
    );
    await tester.enterText(number('SSI'), '810100');
    await tester.pumpAndSettle();

    expect(session.working.affiliations, ['SSI']);
    expect(session.working.affiliationNumbers, {'SSI': '810100'});
    expect(session.changedCardIds, {'header'});
  });

  testWidgets('clearing a number removes it and keeps the others', (
    tester,
  ) async {
    final session = await pump(
      tester,
      affiliations: ['SSI', 'PADI'],
      numbers: {'SSI': '810100', 'PADI': 'S-1'},
    );

    await tester.enterText(number('SSI'), '');
    await tester.pumpAndSettle();
    expect(session.working.affiliationNumbers, {'PADI': 'S-1'});
  });

  testWidgets('typing the stored number with a hash is no change', (
    tester,
  ) async {
    final session = await pump(
      tester,
      affiliations: ['SSI'],
      numbers: {'SSI': '810100'},
    );

    await tester.enterText(number('SSI'), '#810100');
    await tester.pumpAndSettle();
    expect(session.isDirty, isFalse);
  });

  testWidgets('an agency chosen again gets its number back', (tester) async {
    final session = await pump(tester, affiliations: ['SSI']);
    await tester.enterText(number('SSI'), '810100');
    await tester.pumpAndSettle();

    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    expect(number('SSI'), findsNothing);
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();

    expect(find.text('810100'), findsOneWidget);
    expect(session.working.affiliationNumbers, {'SSI': '810100'});
  });

  testWidgets('an agency chosen and dropped again leaves nothing to save', (
    tester,
  ) async {
    final session = await pump(tester);
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    await tester.enterText(number('SSI'), '810100');
    await tester.pumpAndSettle();

    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    expect(session.isDirty, isFalse);
  });

  testWidgets('a stored number put back by choosing again is no change', (
    tester,
  ) async {
    final session = await pump(
      tester,
      affiliations: ['SSI'],
      numbers: {'SSI': '810100'},
    );
    await tester.enterText(number('SSI'), '999');
    await tester.pumpAndSettle();
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    expect(session.working.affiliationNumbers, {'SSI': '999'});

    await tester.enterText(number('SSI'), '810100');
    await tester.pumpAndSettle();
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    await tester.tap(chip('SSI'));
    await tester.pumpAndSettle();
    expect(session.isDirty, isFalse);
  });

  testWidgets('More agencies adds any agency the app knows', (tester) async {
    final session = await pump(tester, affiliations: ['PADI']);

    await search(tester, 'snsi');
    await tester.tap(
      find.byKey(
        ValueKey('agency-picker-row-${CertificationAgency.snsi.name}'),
      ),
    );
    await tester.pumpAndSettle();

    expect(session.working.affiliations, ['PADI', 'SNSI']);
    expect(chip('SNSI'), findsOneWidget);
    expect(number('SNSI'), findsOneWidget);
  });

  testWidgets('picking an agency already chosen changes nothing', (
    tester,
  ) async {
    final session = await pump(tester, affiliations: ['SSI']);

    await search(tester, 'ssi');
    await tester.tap(
      find.byKey(ValueKey('agency-picker-row-${CertificationAgency.ssi.name}')),
    );
    await tester.pumpAndSettle();
    expect(session.isDirty, isFalse);
  });

  testWidgets('the picker leaves out Other, which names no agency', (
    tester,
  ) async {
    await pump(tester);

    await search(tester, 'other');
    expect(
      find.byKey(
        ValueKey('agency-picker-row-${CertificationAgency.other.name}'),
      ),
      findsNothing,
    );
  });

  // Affiliations are stored comma separated.
  testWidgets('a custom agency with a comma stays one affiliation', (
    tester,
  ) async {
    final session = await pump(tester);

    await search(tester, 'reef');
    await tester.tap(find.byKey(const ValueKey('agency-picker-row-reef')));
    await tester.pumpAndSettle();
    expect(session.working.affiliations, ['Reef Inc']);
  });

  testWidgets('a custom agency made from the picker becomes an affiliation', (
    tester,
  ) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    await DatabaseService.instance.database.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('a', 'A', 0, 0)",
    );
    final session = await pump(tester);

    await search(tester, 'zzz');
    await tester.tap(find.byKey(const ValueKey('agency-picker-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Club X');
    await tester.tap(find.widgetWithText(FilledButton, l.common_action_save));
    await tester.pumpAndSettle();
    expect(session.working.affiliations, ['Club X']);
  });

  testWidgets('a number stops at 40 characters', (tester) async {
    final session = await pump(tester, affiliations: ['SSI']);

    await tester.enterText(number('SSI'), '1' * 50);
    await tester.pumpAndSettle();
    expect(session.working.affiliationNumbers['SSI'], '1' * 40);
  });

  testWidgets('many agencies with long numbers fit a phone', (tester) async {
    final all = [...diveCenterAffiliationChoices, 'A Long Custom Agency Name'];
    await pump(
      tester,
      affiliations: all,
      numbers: {for (final a in all) a: 'W' * 40},
      width: 360,
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNWidgets(all.length));
  });
}
