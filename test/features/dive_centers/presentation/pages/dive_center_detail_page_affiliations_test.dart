import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_affiliations_editor.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_detail_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The detail page shows the number each agency gives a center (issue #5661).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> pumpDetail(
    WidgetTester tester, {
    required List<String> affiliations,
    required Map<String, String> numbers,
  }) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final now = DateTime(2026);
    final center = await DiveCenterRepository().createDiveCenter(
      DiveCenter(
        id: '',
        name: 'Toucan Diving',
        affiliations: affiliations,
        affiliationNumbers: numbers,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/dive-centers/${center.id}',
      routes: [
        GoRoute(
          path: '/dive-centers/:id',
          builder: (_, s) =>
              DiveCenterDetailPage(centerId: s.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a chip carries its number, and one without is a name alone', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      affiliations: ['SSI', 'PADI'],
      numbers: {'SSI': '810100'},
    );
    expect(find.text('SSI #810100'), findsOneWidget);
    expect(find.text('PADI'), findsOneWidget);
  });

  testWidgets('many long numbers fit a phone', (tester) async {
    final all = [...diveCenterAffiliationChoices, 'A Long Custom Agency Name'];
    await pumpDetail(
      tester,
      affiliations: all,
      numbers: {for (final a in all) a: 'W' * 40},
    );
    expect(tester.takeException(), isNull);
    expect(find.text('SSI #${'W' * 40}'), findsOneWidget);
  });
}
