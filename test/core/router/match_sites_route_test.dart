import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_match_review_page.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

/// The site review's route hands the page the dives it was opened for, and
/// the profile they went to when it is not the active one (issue #5967).
void main() {
  late ProviderContainer container;
  late GoRouter router;

  setUp(() {
    container = ProviderContainer(
      overrides: [hasAnyDiversProvider.overrideWith((ref) async => true)],
    );
    router = container.read(appRouterProvider);
  });

  tearDown(() => container.dispose());

  Future<SiteMatchReviewPage> pageAt(
    WidgetTester tester,
    String location, {
    Object? extra,
  }) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox.shrink();
        },
      ),
    );
    final uri = Uri.parse(location);
    final route = router.configuration.findMatch(uri).last.route;
    expect(route.name, 'siteMatchReview');
    return route.builder!(
          context,
          GoRouterState(
            router.configuration,
            uri: uri,
            matchedLocation: uri.path,
            fullPath: uri.path,
            pathParameters: const {},
            extra: extra,
            pageKey: const ValueKey('match-sites'),
          ),
        )
        as SiteMatchReviewPage;
  }

  testWidgets('the active profile\'s dives need no profile', (tester) async {
    final page = await pageAt(
      tester,
      SiteMatchReviewPage.location(),
      extra: <dynamic>['d1'],
    );
    expect(page.diveIds, ['d1']);
    expect(page.diverId, isNull);
  });

  testWidgets('another profile\'s dives come with it', (tester) async {
    final page = await pageAt(
      tester,
      SiteMatchReviewPage.location(diverId: 'diver-2'),
      extra: <dynamic>['d1'],
    );
    expect(page.diveIds, ['d1']);
    expect(page.diverId, 'diver-2');
  });
}
