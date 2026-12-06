import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_picker_sheet.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_swatch.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/certification_agency_dropdown.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The agency picker sheet behind the agency field (issue #1648).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('a', 'Alex', 0, 0)",
    );
    await CustomCertificationRepository().createAgency(
      diverId: 'a',
      name: 'Club Zurich',
      isShared: false,
    );
  });
  tearDown(tearDownTestDatabase);

  Future<ValueNotifier<String>> pumpField(
    WidgetTester tester, {
    String value = 'padi',
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final selected = ValueNotifier(value);
    addTearDown(selected.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'a'),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: selected,
              builder: (context, v, _) => CertificationAgencyDropdown(
                value: v,
                onChanged: (id) => selected.value = id,
                labelText: 'Agency',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return selected;
  }

  Finder row(String id) => find.byKey(ValueKey('agency-picker-row-$id'));

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byType(CertificationAgencyDropdown));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(
      find.byKey(const ValueKey('agency-picker-search')),
      text,
    );
    await tester.pumpAndSettle();
  }

  for (final (label, size) in [
    ('phone', const Size(390, 844)),
    ('desktop', const Size(1280, 800)),
  ]) {
    testWidgets('search narrows to one agency and a tap selects it ($label)', (
      tester,
    ) async {
      final selected = await pumpField(tester, size: size);
      await open(tester);
      expect(
        find.byType(size.width < 600 ? BottomSheet : Dialog),
        findsOneWidget,
      );

      await search(tester, 'vdst');
      expect(row('vdst'), findsOneWidget);
      expect(row('padi'), findsNothing);
      expect(find.text('Verband Deutscher Sporttaucher'), findsOneWidget);

      await tester.tap(row('vdst'));
      await tester.pumpAndSettle();
      expect(selected.value, 'vdst');
      expect(row('vdst'), findsNothing, reason: 'the picker closed');
      expect(find.text('VDST'), findsOneWidget);
    });
  }

  testWidgets('a group chip filters the list', (tester) async {
    await pumpField(tester);
    await open(tester);
    await tester.tap(
      find.byKey(ValueKey('agency-picker-group-${AgencyGroup.technical.name}')),
    );
    await tester.pumpAndSettle();
    expect(row('andi'), findsOneWidget);
    expect(row('naui'), findsNothing);
    expect(row('other'), findsNothing);
  });

  testWidgets('custom agencies come first under All', (tester) async {
    await pumpField(tester);
    await open(tester);
    expect(find.text('Your agencies'), findsOneWidget);
    expect(find.text('Club Zurich'), findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Club Zurich'),
          matching: find.byType(ListTile),
        ),
        matching: find.byType(AgencySwatch),
      ),
      findsOneWidget,
      reason: 'custom agencies keep their colour swatch, as on the page',
    );
  });

  testWidgets('no match says so and still offers a custom agency', (
    tester,
  ) async {
    await pumpField(tester);
    await open(tester);
    await search(tester, 'zzzz');
    expect(find.text('No agency matches'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agency-picker-add')));
    await tester.pumpAndSettle();
    expect(row('vdst'), findsNothing, reason: 'the picker closed');
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('an unknown stored agency still shows as the value', (
    tester,
  ) async {
    await pumpField(tester, value: 'notAnAgency');
    expect(find.text('notAnAgency'), findsOneWidget);
  });

  testWidgets('the multi picker returns the ticked built-ins', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Set<CertificationAgency>? result;
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'a'),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showAgencyMultiPicker(
                context,
                selected: {CertificationAgency.padi},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Club Zurich'), findsNothing, reason: 'built-ins only');
    await search(tester, 'nob');
    await tester.tap(row('nob'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, {CertificationAgency.padi, CertificationAgency.nob});
  });

  // A currency rule can name Other, as the rule editor always allowed.
  testWidgets('the multi picker offers Other', (tester) async {
    Set<CertificationAgency>? result;
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'a'),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showAgencyMultiPicker(
                context,
                selected: const {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await search(tester, 'other');
    await tester.tap(row('other'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, {CertificationAgency.other});
  });
}
