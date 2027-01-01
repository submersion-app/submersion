import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart'
    show BuddyWithDiveCount;
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// On a dive at a shop, the buddy picker lists the shop's people first
/// (issue #5814).
void main() {
  final now = DateTime.utc(2026);

  BuddyWithDiveCount entry(String id, String name, {bool favorite = false}) =>
      BuddyWithDiveCount(
        buddy: Buddy(
          id: id,
          name: name,
          isFavorite: favorite,
          createdAt: now,
          updatedAt: now,
        ),
        diveCount: 0,
      );

  final buddies = [
    entry('sam', 'Sam Keller', favorite: true),
    entry('maria', 'Maria Lopez', favorite: true),
    entry('javier', 'Javier Ruiz'),
    entry('tara', 'Tara Wong'),
  ];

  final staff = BuddyGroup(
    id: 'g1',
    diverId: 'd1',
    name: 'Ocean Divers staff',
    diveCenterId: 'c1',
    memberIds: const ['maria', 'javier'],
    createdAt: now,
    updatedAt: now,
  );

  Future<void> open(WidgetTester tester, {String? centerId}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          allDiveRolesProvider.overrideWith((ref) async => <DiveRole>[]),
          allBuddiesWithDiveCountProvider.overrideWith((ref) async => buddies),
          buddySearchWithDiveCountProvider.overrideWith(
            (ref, query) async => [
              for (final b in buddies)
                if (b.buddy.name.toLowerCase().contains(query.toLowerCase())) b,
            ],
          ),
          buddyGroupsForCenterProvider(
            'c1',
          ).overrideWith((ref) async => [staff]),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BuddyPicker(
              diveCenterId: centerId,
              selectedBuddies: const [],
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('the shop group leads, then favourites, then all buddies', (
    tester,
  ) async {
    await open(tester, centerId: 'c1');
    expect(find.text('Ocean Divers staff'), findsOneWidget);
    expect(find.text('All buddies'), findsOneWidget);
    expect(find.text('Maria Lopez'), findsOneWidget);
    expect(
      top(tester, 'Ocean Divers staff'),
      lessThan(top(tester, 'Maria Lopez')),
    );
    expect(top(tester, 'Javier Ruiz'), lessThan(top(tester, 'Favorites')));
    expect(top(tester, 'Favorites'), lessThan(top(tester, 'Sam Keller')));
    expect(top(tester, 'All buddies'), lessThan(top(tester, 'Tara Wong')));
  });

  testWidgets('folding the shop hides its people and nobody repeats', (
    tester,
  ) async {
    await open(tester, centerId: 'c1');
    await tester.tap(find.text('Ocean Divers staff'));
    await tester.pumpAndSettle();
    expect(find.text('Maria Lopez'), findsNothing);
    expect(find.text('Javier Ruiz'), findsNothing);
    expect(find.text('Tara Wong'), findsOneWidget);
  });

  testWidgets('a dive with no centre keeps the picker as it was', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Ocean Divers staff'), findsNothing);
    expect(find.text('All buddies'), findsNothing);
    expect(find.text('Favorites'), findsOneWidget);
  });

  testWidgets('searching flattens the shop section', (tester) async {
    await open(tester, centerId: 'c1');
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Ocean Divers staff'), findsNothing);
    expect(find.text('Maria Lopez'), findsOneWidget);
  });
}
