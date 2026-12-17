import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_groups_page.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../fake_buddy_group_repository.dart';

/// The page listing the diver's buddy groups (issue #5814).
void main() {
  final t = DateTime.utc(2026);

  BuddyGroup group(
    String id,
    String name, {
    String? centerId,
    int members = 0,
  }) => BuddyGroup(
    id: id,
    diverId: 'd1',
    name: name,
    diveCenterId: centerId,
    memberIds: [for (var i = 0; i < members; i++) 'b$i'],
    createdAt: t,
    updatedAt: t,
  );

  Future<GoRouter> pump(
    WidgetTester tester,
    List<BuddyGroup> groups, {
    Size size = const Size(1024, 800),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/buddies/groups',
      routes: [
        GoRoute(
          path: '/buddies/groups',
          builder: (context, state) => const BuddyGroupsPage(),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => const Text('new group'),
            ),
            GoRoute(
              path: ':groupId',
              builder: (context, state) =>
                  Text('group ${state.pathParameters['groupId']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          buddyGroupRepositoryProvider.overrideWithValue(
            FakeBuddyGroupRepository(groups),
          ),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          allDiveCentersProvider.overrideWith(
            (ref) async => [
              DiveCenter(
                id: 'c1',
                name: 'Ocean Divers Cozumel',
                createdAt: t,
                updatedAt: t,
              ),
            ],
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('lists each group with its centre and member count', (
    tester,
  ) async {
    await pump(tester, [
      group('g1', 'Staff', centerId: 'c1', members: 2),
      group('g2', 'Thursday club', members: 1),
    ]);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Ocean Divers Cozumel · 2 buddies'), findsOneWidget);
    expect(find.text('1 buddy'), findsOneWidget);
  });

  testWidgets('tapping a group opens it and the button makes a new one', (
    tester,
  ) async {
    final router = await pump(tester, [group('g1', 'Staff')]);
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    expect(find.text('group g1'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('new group'), findsOneWidget);
  });

  testWidgets('no groups shows the invitation', (tester) async {
    await pump(tester, []);
    expect(find.text('Group your buddies'), findsOneWidget);
  });

  testWidgets('thirty groups with long names fit a phone', (tester) async {
    await pump(tester, [
      for (var i = 0; i < 30; i++)
        group(
          'g$i',
          'Group $i: Ocean Divers Cozumel staff and the Tuesday night crew',
          centerId: i.isEven ? 'c1' : null,
          members: i,
        ),
    ], size: const Size(375, 812));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a load error is not shown as a raw exception', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          buddyGroupsProvider.overrideWith(
            (ref) async => throw StateError('db locked'),
          ),
          allDiveCentersProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BuddyGroupsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bad state: db locked'), findsNothing);
    expect(find.textContaining('Error'), findsOneWidget);
  });
}
