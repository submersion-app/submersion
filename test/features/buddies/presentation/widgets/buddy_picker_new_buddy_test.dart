import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart'
    show BuddyWithDiveCount;
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_new_sitting.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';

import '../../../../helpers/test_app.dart';

/// "Add New Buddy" in the dive edit picker (issue #1987): the search text
/// starts the new buddy's name, and the buddy created goes on the dive
/// through the role sheet.
void main() {
  final now = DateTime(2024);
  final roles = [
    for (final (i, id) in DiveRole.builtInIds.indexed)
      DiveRole(
        id: id,
        name: id,
        isBuiltIn: true,
        sortOrder: i,
        createdAt: now,
        updatedAt: now,
      ),
  ];
  final created = Buddy(
    id: 'new',
    name: 'Jane Doe',
    createdAt: now,
    updatedAt: now,
  );

  late Object? pushedExtra;
  late bool pushed;
  late List<List<BuddyWithRole>> changes;

  setUp(() {
    pushedExtra = null;
    pushed = false;
    changes = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    Map<String, List<Certification>> certs = const {},
    bool certsFail = false,
  }) async {
    tester.view.physicalSize = const Size(640, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => BuddyPicker(
                selectedBuddies: changes.isEmpty ? const [] : changes.last,
                onChanged: (b) => setState(() => changes.add(b)),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/buddies/new',
          builder: (context, state) {
            pushed = true;
            pushedExtra = state.extra;
            return Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => context.pop(created),
                    child: const Text('save buddy'),
                  ),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('cancel buddy'),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          allDiveRolesProvider.overrideWith((ref) async => roles),
          allBuddiesProvider.overrideWith((ref) async => const <Buddy>[]),
          allBuddiesWithDiveCountProvider.overrideWith(
            (ref) async => const <BuddyWithDiveCount>[],
          ),
          buddySearchWithDiveCountProvider.overrideWith(
            (ref, query) async => const <BuddyWithDiveCount>[],
          ),
          allBuddyCertificationsProvider.overrideWith(
            (ref) async => certsFail
                ? throw StateError('certifications unreadable')
                : certs,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
  }

  Finder searchField() => find.descendant(
    of: find.byType(DraggableScrollableSheet),
    matching: find.byType(TextField),
  );

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(searchField(), text);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
  }

  Future<void> addNewBuddy(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.person_add));
    await tester.pumpAndSettle();
  }

  String? seededName() => NewBuddySeed.fromRouteExtra(pushedExtra)?.name;

  String searchText() =>
      (searchField().evaluate().single.widget as TextField).controller!.text;

  testWidgets('Add New Buddy passes the trimmed search as the name', (
    tester,
  ) async {
    await pump(tester);
    await search(tester, '  Jane Doe ');
    await addNewBuddy(tester);

    expect(pushed, isTrue);
    expect(seededName(), 'Jane Doe');
  });

  testWidgets('the name is the typed text, before the search catches up', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(searchField(), 'Jane');
    await tester.pump();
    await addNewBuddy(tester);

    expect(seededName(), 'Jane');
  });

  testWidgets('an empty search opens a blank form', (tester) async {
    await pump(tester);
    await addNewBuddy(tester);

    expect(pushed, isTrue);
    expect(pushedExtra, isNull);
  });

  testWidgets('a search of only spaces opens a blank form', (tester) async {
    await pump(tester);
    await search(tester, '   ');
    await addNewBuddy(tester);

    expect(pushed, isTrue);
    expect(pushedExtra, isNull);
  });

  testWidgets('a created buddy opens the role sheet and Done adds them as '
      'Buddy', (tester) async {
    await pump(tester);
    await search(tester, 'Jane Doe');
    await addNewBuddy(tester);
    await tester.tap(find.text('save buddy'));
    await tester.pumpAndSettle();

    expect(find.text('Select Role for Jane Doe'), findsOneWidget);
    expect(searchText(), isEmpty);

    // The role sheet's Done, above the picker sheet's own.
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(find.text('Select Role for Jane Doe'), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final added = changes.single.single;
    expect(added.buddy.id, 'new');
    expect(added.roles.map((r) => r.id), [DiveRole.builtInBuddy().id]);
  });

  testWidgets('a buddy created with an instructor card gets Instructor '
      'first in the role sheet', (tester) async {
    await pump(
      tester,
      certs: {
        'new': [
          Certification(
            id: 'cert-1',
            buddyId: 'new',
            name: 'Instructor',
            agency: CertificationAgency.padi.name,
            level: CertificationLevel.instructor.name,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      },
    );
    await search(tester, 'Jane Doe');
    await addNewBuddy(tester);
    await tester.tap(find.text('save buddy'));
    await tester.pumpAndSettle();

    final instructorTile = find.ancestor(
      of: find.text('Instructor'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(
        of: instructorTile,
        matching: find.byIcon(Icons.workspace_premium),
      ),
      findsOneWidget,
    );
    expect(
      tester.getCenter(find.text('Instructor')).dy,
      lessThan(tester.getCenter(find.text('Buddy')).dy),
    );
  });

  testWidgets('certifications that cannot be read still open the role '
      'sheet', (tester) async {
    await pump(tester, certsFail: true);
    await search(tester, 'Jane Doe');
    await addNewBuddy(tester);
    await tester.tap(find.text('save buddy'));
    await tester.pumpAndSettle();

    expect(find.text('Select Role for Jane Doe'), findsOneWidget);
  });

  testWidgets('dismissing the role sheet leaves the buddy off the dive', (
    tester,
  ) async {
    await pump(tester);
    await search(tester, 'Jane Doe');
    await addNewBuddy(tester);
    await tester.tap(find.text('save buddy'));
    await tester.pumpAndSettle();
    expect(find.text('Select Role for Jane Doe'), findsOneWidget);

    // The barrier above the role sheet.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Select Role for Jane Doe'), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(changes.single, isEmpty);
  });

  testWidgets('a cancelled new buddy opens no role sheet and keeps the '
      'search', (tester) async {
    await pump(tester);
    await search(tester, 'Jane Doe');
    await addNewBuddy(tester);
    await tester.tap(find.text('cancel buddy'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Select Role for'), findsNothing);
    expect(searchText(), 'Jane Doe');
  });
}
