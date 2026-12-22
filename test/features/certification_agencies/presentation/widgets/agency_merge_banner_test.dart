import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';
import 'package:submersion/features/certification_agencies/data/services/custom_agency_merger.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/pages/certification_agency_edit_page.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The "now built in" banner on a custom agency's page (issue #1648).
void main() {
  late AppDatabase db;

  Future<void> insertAgency(String id, String owner, String name) =>
      db.customStatement(
        'INSERT INTO custom_certification_agencies (id, diver_id, name, '
        'color_argb, is_shared, created_at, updated_at) '
        'VALUES (?, ?, ?, 4278190080, 1, 0, 0)',
        [id, owner, name],
      );

  Future<void> insertCert(String id, String diverId, String agency) =>
      db.customStatement(
        'INSERT INTO certifications (id, diver_id, name, agency, '
        'created_at, updated_at) VALUES (?, ?, ?, ?, 0, 0)',
        [id, diverId, 'Card $id', agency],
      );

  setUp(() async {
    db = await setUpTestDatabase();
    for (final (id, name) in [('a', 'Alex'), ('b', 'Blake')]) {
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 0, 0)',
        [id, name],
      );
    }
    // Custom agencies from before IDDA was built in.
    await insertAgency('u-idda', 'a', 'idda');
    await insertAgency('u-club', 'a', 'Club Zurich');
  });
  tearDown(tearDownTestDatabase);

  Future<void> pump(
    WidgetTester tester,
    String agencyId, {
    String viewer = 'a',
    CustomAgencyMerger? merger,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => viewer),
          if (merger != null)
            customAgencyMergerProvider.overrideWithValue(merger),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        CertificationAgencyEditPage(agencyId: agencyId),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  final switchAction = find.text('Switch to IDDA');

  testWidgets('the owner sees the banner and the switch action', (
    tester,
  ) async {
    await pump(tester, 'u-idda');
    expect(find.text('IDDA is now a built-in agency.'), findsOneWidget);
    expect(switchAction, findsOneWidget);
  });

  testWidgets('another diver sees the banner without the action', (
    tester,
  ) async {
    await pump(tester, 'u-idda', viewer: 'b');
    expect(find.text('IDDA is now a built-in agency.'), findsOneWidget);
    expect(switchAction, findsNothing);
  });

  testWidgets('no banner for a name no built-in carries', (tester) async {
    await pump(tester, 'u-club');
    expect(find.textContaining('is now a built-in agency'), findsNothing);
  });

  testWidgets('confirming moves the records, names the other diver and '
      'returns to the list', (tester) async {
    await insertCert('c1', 'a', 'u-idda');
    await insertCert('c2', 'b', 'u-idda');
    await pump(tester, 'u-idda');

    await tester.tap(switchAction);
    await tester.pumpAndSettle();
    expect(find.text('Switch to IDDA?'), findsOneWidget);
    expect(find.textContaining('2 certifications'), findsOneWidget);
    expect(find.text('This includes records of Blake.'), findsOneWidget);

    await tester.tap(find.text('Switch'));
    await tester.pumpAndSettle();

    expect(
      await CustomCertificationRepository().getAgencyById('u-idda'),
      isNull,
    );
    final agencies = await db
        .customSelect('SELECT DISTINCT agency FROM certifications')
        .get();
    expect(agencies.map((r) => r.read<String>('agency')), ['idda']);
    expect(find.text('open'), findsOneWidget, reason: 'back on the list');
  });

  testWidgets('a double tap opens one confirmation', (tester) async {
    await pump(tester, 'u-idda');
    await tester.tap(switchAction);
    await tester.tap(switchAction, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Switch to IDDA?'), findsOneWidget);

    await tester.tap(find.text('Switch'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget, reason: 'back on the list');
  });

  testWidgets('cancelling changes nothing', (tester) async {
    await insertCert('c1', 'a', 'u-idda');
    await pump(tester, 'u-idda');
    await tester.tap(switchAction);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      await CustomCertificationRepository().getAgencyById('u-idda'),
      isNotNull,
    );
  });

  testWidgets('an unused agency says nothing moves', (tester) async {
    await pump(tester, 'u-idda');
    await tester.tap(switchAction);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nothing uses this custom agency. It will be removed, and IDDA is '
        'offered from now on.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an unused agency still says its custom certifications move', (
    tester,
  ) async {
    await db.customStatement(
      'INSERT INTO custom_certification_levels (id, diver_id, agency_id, '
      'name, is_progression, sort_order, is_shared, created_at, updated_at) '
      "VALUES ('l1', 'a', 'u-idda', 'Cave Explorer', 0, 0, 0, 0, 0)",
    );
    await pump(tester, 'u-idda');
    await tester.tap(switchAction);
    await tester.pumpAndSettle();
    expect(
      find.text('Its 1 custom certification moves to IDDA.'),
      findsOneWidget,
    );
  });

  testWidgets('certifications and courses are both counted', (tester) async {
    await insertCert('c1', 'a', 'u-idda');
    await db.customStatement(
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
      "created_at, updated_at) VALUES ('k1', 'a', 'Course', 'u-idda', 0, 0, 0)",
    );
    await pump(tester, 'u-idda');
    await tester.tap(switchAction);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 certification and 1 course'), findsOneWidget);
  });

  testWidgets('a failed merge says so and stays on the page', (tester) async {
    await pump(tester, 'u-idda', merger: _FailingMerger());
    await tester.tap(switchAction);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(switchAction, findsOneWidget, reason: 'still on the page');
  });
}

class _FailingMerger extends CustomAgencyMerger {
  @override
  Future<void> merge(
    String customId,
    CertificationAgency target, {
    required String actingDiverId,
  }) => Future.error(StateError('disk full'));
}
