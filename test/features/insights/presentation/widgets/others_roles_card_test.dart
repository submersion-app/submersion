import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/insights/domain/others_roles.dart';
import 'package:submersion/features/insights/presentation/providers/others_roles_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/others_roles_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The Roles of others card on Insights > Social (issue #5581).
void main() {
  final epoch = DateTime(2020);
  DiveRole role(String id, String name, {bool builtIn = true}) => DiveRole(
    id: id,
    name: name,
    isBuiltIn: builtIn,
    createdAt: epoch,
    updatedAt: epoch,
  );
  final roles = {
    'student': role('student', 'Student'),
    'diveGuide': role('diveGuide', 'Dive Guide'),
    'captain': role('captain', 'Boat Captain', builtIn: false),
  };
  const stats = [
    OthersRoleStat(
      roleId: 'student',
      diveCount: 5,
      people: [
        OthersRolePerson(buddyId: 'anna', name: 'Anna', diveCount: 4),
        OthersRolePerson(buddyId: 'ben', name: 'Ben', diveCount: 1),
      ],
    ),
    OthersRoleStat(
      roleId: 'diveGuide',
      diveCount: 3,
      people: [OthersRolePerson(buddyId: 'lea', name: 'Lea', diveCount: 3)],
    ),
    OthersRoleStat(
      roleId: 'captain',
      diveCount: 2,
      people: [OthersRolePerson(buddyId: 'sam', name: 'Sam', diveCount: 2)],
    ),
  ];

  late List<String> opened;

  Future<void> pump(
    WidgetTester tester, {
    List<OthersRoleStat> data = stats,
    Map<String, int> ranks = const {'captain': 0, 'diveGuide': 1, 'student': 2},
  }) async {
    opened = [];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: OthersRolesCard()),
          ),
        ),
        GoRoute(
          path: '/buddies/:id',
          builder: (_, state) {
            opened.add(state.pathParameters['id']!);
            return const Scaffold(body: Text('buddy page'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          othersRoleStatsProvider.overrideWith((ref) async => data),
          diveRoleMapProvider.overrideWith((ref) async => roles),
          diveRoleRanksProvider.overrideWithValue(ranks),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('bars follow the diver\'s role order', (tester) async {
    await pump(tester);
    expect(top(tester, 'Boat Captain'), lessThan(top(tester, 'Dive Guide')));
    expect(top(tester, 'Dive Guide'), lessThan(top(tester, 'Student')));
  });

  testWidgets('each bar counts dives and people', (tester) async {
    await pump(tester);
    expect(find.text('5 dives'), findsOneWidget);
    expect(find.text('2 people'), findsOneWidget);
    expect(find.text('1 person'), findsNWidgets(2));
  });

  testWidgets('on a phone the people count is shown whole, on its own line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      data: [
        OthersRoleStat(
          roleId: 'student',
          diveCount: 1696,
          people: [
            for (var i = 0; i < 178; i++)
              OthersRolePerson(buddyId: 'p$i', name: 'P$i', diveCount: 1),
          ],
        ),
      ],
    );
    final people = find.text('178 people');
    expect(people, findsOneWidget);
    // Laid out whole: no ellipsis cut it short.
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: people, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(
      tester.getTopLeft(people).dy,
      greaterThan(tester.getTopLeft(find.textContaining('dives')).dy),
    );
  });

  testWidgets('a tap lists the people, most dives first, and a person opens '
      'their page', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Student'));
    await tester.pumpAndSettle();
    expect(find.text('Student · 2 people'), findsOneWidget);
    expect(top(tester, 'Anna'), lessThan(top(tester, 'Ben')));
    expect(find.text('4 dives'), findsOneWidget);
    await tester.tap(find.text('Ben'));
    await tester.pumpAndSettle();
    expect(opened, ['ben']);
  });

  testWidgets('no roles in scope shows the empty state', (tester) async {
    await pump(tester, data: const []);
    expect(find.text('No one else was on these dives'), findsOneWidget);
  });

  test('roles missing from the order follow the ranked ones', () {
    final ordered = othersRolesInDiverOrder(stats, const {'diveGuide': 0});
    expect(
      [for (final s in ordered) s.roleId],
      ['diveGuide', 'captain', 'student'],
    );
  });
}
