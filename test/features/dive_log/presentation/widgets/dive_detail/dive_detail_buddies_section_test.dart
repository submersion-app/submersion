import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_mirror_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_buddies_section.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';

final _now = DateTime(2024, 1, 1);

final _testRoles = [
  for (final (i, id) in DiveRole.builtInIds.indexed)
    DiveRole(
      id: id,
      name: id,
      isBuiltIn: true,
      sortOrder: i,
      createdAt: _now,
      updatedAt: _now,
    ),
];

Uint8List _jpeg() {
  final image = img.Image(width: 32, height: 32);
  img.fill(image, color: img.ColorRgb8(10, 20, 30));
  return Uint8List.fromList(img.encodeJpg(image, quality: 80));
}

Diver _diver(String id, String name, {Uint8List? photo}) =>
    Diver(id: id, name: name, photo: photo, createdAt: _now, updatedAt: _now);

Dive _dive({String? diverId}) => Dive(
  id: 'dive-1',
  diverId: diverId,
  dateTime: _now,
  diverRoleIds: const [DiveRole.rearGuardId],
);

Widget _buildSection({
  required Dive dive,
  Map<String, Diver> diversById = const {},
  Diver? currentDiver,
  bool ownerNeverLoads = false,
  List<BuddyWithRole> buddies = const <BuddyWithRole>[],
  List<DiveRole>? roles,
}) {
  return ProviderScope(
    overrides: [
      buddiesForDiveProvider(dive.id).overrideWith((ref) async => buddies),
      allDiveRolesProvider.overrideWith((ref) async => roles ?? _testRoles),
      siblingDivesProvider(dive.id).overrideWith((ref) async => const []),
      diverByIdProvider.overrideWith(
        (ref, id) => ownerNeverLoads
            ? Completer<Diver?>().future
            : Future.value(diversById[id]),
      ),
      currentDiverProvider.overrideWith((ref) async => currentDiver),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(child: DiveBuddiesSection(dive: dive)),
      ),
    ),
  );
}

BuddyWithRole _person(String id, String name, List<String> roleIds) =>
    BuddyWithRole(
      buddy: Buddy(id: id, name: name, createdAt: _now, updatedAt: _now),
      roles: [
        for (final roleId in roleIds)
          _testRoles.firstWhere((r) => r.id == roleId),
      ],
    );

void main() {
  group('people in the diver\'s role order (#5581)', () {
    final people = [
      _person('1', 'Zoe', [DiveRole.studentId]),
      _person('2', 'Anna', [DiveRole.studentId]),
      _person('3', 'Max', [DiveRole.buddyId]),
      _person('4', 'Lea', [DiveRole.diveMasterId, DiveRole.diveGuideId]),
    ];

    double top(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text)).dy;

    testWidgets('people group by role, then by name', (tester) async {
      await tester.pumpWidget(_buildSection(dive: _dive(), buddies: people));
      await tester.pumpAndSettle();
      // Default order: buddy, diveGuide, instructor, student, diveMaster, ...
      expect(top(tester, 'Max'), lessThan(top(tester, 'Lea')));
      expect(top(tester, 'Lea'), lessThan(top(tester, 'Anna')));
      expect(top(tester, 'Anna'), lessThan(top(tester, 'Zoe')));
      // Each person's roles in the same order.
      expect(find.text('Dive Guide, Divemaster'), findsOneWidget);
    });

    testWidgets('a reordered role list reorders the people', (tester) async {
      final byId = {for (final r in _testRoles) r.id: r};
      final reordered = [
        byId[DiveRole.studentId]!,
        byId[DiveRole.diveMasterId]!,
        for (final r in _testRoles)
          if (r.id != DiveRole.studentId && r.id != DiveRole.diveMasterId) r,
      ];
      await tester.pumpWidget(
        _buildSection(dive: _dive(), buddies: people, roles: reordered),
      );
      await tester.pumpAndSettle();
      expect(top(tester, 'Anna'), lessThan(top(tester, 'Zoe')));
      expect(top(tester, 'Zoe'), lessThan(top(tester, 'Lea')));
      expect(top(tester, 'Lea'), lessThan(top(tester, 'Max')));
      expect(find.text('Divemaster, Dive Guide'), findsOneWidget);
    });
  });

  group('own role tile (#4458)', () {
    testWidgets("shows the dive owner's photo and name", (tester) async {
      final photo = _jpeg();
      await tester.pumpWidget(
        _buildSection(
          dive: _dive(diverId: 'diver-1'),
          diversById: {'diver-1': _diver('diver-1', 'Eric G', photo: photo)},
        ),
      );
      await tester.pumpAndSettle();

      final avatar = tester.widget<ProfileAvatar>(find.byType(ProfileAvatar));
      expect(avatar.photo, same(photo));
      expect(find.text('Eric G'), findsOneWidget);
      expect(find.text('Rear Guard'), findsOneWidget);
      expect(find.text('Me'), findsNothing);
    });

    testWidgets('keeps the person icon when the owner has no photo', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildSection(
          dive: _dive(diverId: 'diver-1'),
          diversById: {'diver-1': _diver('diver-1', 'Eric G')},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.person), findsOneWidget);
      expect(find.byType(ProfileAvatar), findsNothing);
      expect(find.text('Eric G'), findsOneWidget);
    });

    testWidgets('uses the dive owner, not the active diver', (tester) async {
      final ownerPhoto = _jpeg();
      await tester.pumpWidget(
        _buildSection(
          dive: _dive(diverId: 'owner'),
          diversById: {'owner': _diver('owner', 'Owner', photo: ownerPhoto)},
          currentDiver: _diver('active', 'Active Diver', photo: _jpeg()),
        ),
      );
      await tester.pumpAndSettle();

      final avatar = tester.widget<ProfileAvatar>(find.byType(ProfileAvatar));
      expect(avatar.photo, same(ownerPhoto));
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Active Diver'), findsNothing);
    });

    testWidgets('falls back to the active diver for a dive with no owner', (
      tester,
    ) async {
      final photo = _jpeg();
      await tester.pumpWidget(
        _buildSection(
          dive: _dive(),
          currentDiver: _diver('active', 'Active Diver', photo: photo),
        ),
      );
      await tester.pumpAndSettle();

      final avatar = tester.widget<ProfileAvatar>(find.byType(ProfileAvatar));
      expect(avatar.photo, same(photo));
      expect(find.text('Active Diver'), findsOneWidget);
    });

    testWidgets('says Me with the person icon when no diver resolves', (
      tester,
    ) async {
      await tester.pumpWidget(_buildSection(dive: _dive(diverId: 'gone')));
      await tester.pumpAndSettle();

      expect(find.text('Me'), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);
      expect(find.byType(ProfileAvatar), findsNothing);
    });

    testWidgets('says Me when the owner has a blank name', (tester) async {
      await tester.pumpWidget(
        _buildSection(
          dive: _dive(diverId: 'diver-1'),
          diversById: {'diver-1': _diver('diver-1', '  ')},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Me'), findsOneWidget);
    });

    testWidgets('draws a placeholder while the owner loads, without holding '
        'back the card', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _buildSection(dive: _dive(diverId: 'diver-1'), ownerNeverLoads: true),
      );
      await tester.pumpAndSettle();

      // Not "Me" and the icon, which the name and photo would replace a
      // moment later.
      expect(find.text('Me'), findsNothing);
      expect(find.byIcon(Icons.person), findsNothing);
      // The rest of the card is up: a lookup stuck in retries must not hide
      // it behind a spinner.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Buddies'), findsOneWidget);
      expect(find.text('Rear Guard'), findsOneWidget);
      // A screen reader still hears whose roles these are.
      expect(find.bySemanticsLabel(RegExp(r'\bMe\b')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('stays a placeholder while a failed lookup retries', (
      tester,
    ) async {
      final dive = _dive(diverId: 'diver-1');
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          // One retry, after 200 ms.
          retry: (count, _) =>
              count < 1 ? const Duration(milliseconds: 200) : null,
          overrides: [
            buddiesForDiveProvider(
              dive.id,
            ).overrideWith((ref) async => const <BuddyWithRole>[]),
            allDiveRolesProvider.overrideWith((ref) async => _testRoles),
            siblingDivesProvider(dive.id).overrideWith((ref) async => const []),
            diveOwnerProvider.overrideWith((ref, id) async {
              attempts++;
              if (attempts == 1) throw StateError('transient');
              return _diver('diver-1', 'Eric G');
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: DiveBuddiesSection(dive: dive),
              ),
            ),
          ),
        ),
      );
      // The first attempt has failed and the retry is scheduled.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(attempts, 1);
      expect(find.text('Me'), findsNothing);
      expect(find.byIcon(Icons.person), findsNothing);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('Eric G'), findsOneWidget);
    });
  });

  testWidgets('a buddy shows with its name suffix (issue #5795)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildSection(
        dive: _dive(),
        buddies: [
          BuddyWithRole(
            buddy: Buddy(
              id: 'b1',
              name: 'Test Buddy',
              nameSuffix: 'Egypt',
              createdAt: _now,
              updatedAt: _now,
            ),
            roles: [DiveRole.builtInBuddy()],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == 'Test Buddy (Egypt)',
      ),
      findsOneWidget,
    );
    expect(find.text('TB'), findsOneWidget);
  });
}
