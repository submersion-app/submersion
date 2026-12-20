import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_participant_names.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';

/// The legacy scalar fallback is normalized like the junction names: trimmed,
/// and blank treated as nobody. The dive detail page reads the scalar the same
/// way (#1831), so a whitespace-only buddy is not exported as meaningful text.
void main() {
  Dive legacy({String? buddy, String? diveMaster}) => Dive(
    id: 'd',
    dateTime: DateTime(2020, 5, 1),
    buddy: buddy,
    diveMaster: diveMaster,
  );

  test('the scalar fallback is trimmed', () {
    final dive = legacy(buddy: '  Oldbuddy ', diveMaster: '\tOlddm  ');

    expect(dive.resolvedBuddyNames, 'Oldbuddy');
    expect(dive.resolvedDiveMasterNames, 'Olddm');
  });

  test('a blank scalar fallback is nobody', () {
    final dive = legacy(buddy: '   ', diveMaster: '');

    expect(dive.resolvedBuddyNames, isNull);
    expect(dive.resolvedDiveMasterNames, isNull);
  });

  test('anyone with a guide role is a dive master, never a buddy too '
      '(#1221)', () {
    final epoch = DateTime(2026);
    BuddyWithRole person(String name, List<String> roleIds) => BuddyWithRole(
      buddy: Buddy(id: name, name: name, createdAt: epoch, updatedAt: epoch),
      roles: [for (final id in roleIds) DiveRole.synthetic(id)],
    );
    final dive = Dive(
      id: 'd',
      dateTime: DateTime(2026),
      buddies: [
        person('Ana', [DiveRole.buddyId, DiveRole.diveGuideId]),
        person('Ben', [DiveRole.buddyId]),
      ],
    );
    expect(dive.resolvedDiveMasterNames, 'Ana');
    expect(dive.resolvedBuddyNames, 'Ben');
  });

  group('name suffixes (issue #5795)', () {
    final epoch = DateTime(2026);
    BuddyWithRole person(String name, String? suffix, String roleId) =>
        BuddyWithRole(
          buddy: Buddy(
            id: '$name$suffix',
            name: name,
            nameSuffix: suffix,
            createdAt: epoch,
            updatedAt: epoch,
          ),
          roles: [DiveRole.synthetic(roleId)],
        );
    final dive = Dive(
      id: 'd',
      dateTime: DateTime(2026),
      buddies: [
        person('Test Buddy', 'Egypt', DiveRole.buddyId),
        person('Ben', null, DiveRole.buddyId),
        person('Ahmed', 'Dahab guide', DiveRole.diveGuideId),
      ],
    );

    test('the labels carry each suffix, for the dive list', () {
      expect(dive.resolvedBuddyLabels(), 'Test Buddy (Egypt), Ben');
      expect(dive.resolvedDiveMasterLabels(), 'Ahmed (Dahab guide)');
    });

    test('the names stay bare, for the exports', () {
      expect(dive.resolvedBuddyNames, 'Test Buddy, Ben');
      expect(dive.resolvedDiveMasterNames, 'Ahmed');
    });

    test('the dive list Buddy and Dive Master columns show the labels', () {
      expect(DiveField.buddy.extractFromDive(dive), 'Test Buddy (Egypt), Ben');
      expect(DiveField.diveMaster.extractFromDive(dive), 'Ahmed (Dahab guide)');
    });

    test('the labels fall back to the legacy text like the names', () {
      final old = legacy(buddy: ' Oldbuddy ', diveMaster: ' ');
      expect(old.resolvedBuddyLabels(), 'Oldbuddy');
      expect(old.resolvedDiveMasterLabels(), isNull);
    });
  });

  group('the diver\'s role order (issue #5938)', () {
    final epoch = DateTime(2026);
    BuddyWithRole person(String name, List<String> roleIds) => BuddyWithRole(
      buddy: Buddy(id: name, name: name, createdAt: epoch, updatedAt: epoch),
      roles: [for (final id in roleIds) DiveRole.synthetic(id)],
    );
    // The repository hands people over sorted by name.
    final dive = Dive(
      id: 'd',
      dateTime: DateTime(2026),
      buddies: [
        person('Heidi', [DiveRole.otherDiverId]),
        person('Jeff', [DiveRole.otherDiverId]),
        person('Jolene', [DiveRole.buddyId]),
        person('Marc', [DiveRole.buddyId]),
        person('Rosa', [DiveRole.diveGuideId]),
        person('Tom', [DiveRole.diveMasterId]),
      ],
    );
    final ranks = {
      DiveRole.buddyId: 0,
      DiveRole.diveMasterId: 1,
      DiveRole.otherDiverId: 2,
      DiveRole.diveGuideId: 3,
    };

    test('the labels list people by role, then by name', () {
      expect(
        dive.resolvedBuddyLabels(roleRanks: ranks),
        'Jolene, Marc, Heidi, Jeff',
      );
      expect(dive.resolvedDiveMasterLabels(roleRanks: ranks), 'Tom, Rosa');
    });

    test('a person is placed by their best-placed role', () {
      final mixed = Dive(
        id: 'd',
        dateTime: DateTime(2026),
        buddies: [
          person('Ana', [DiveRole.otherDiverId]),
          person('Zoe', [DiveRole.otherDiverId, DiveRole.buddyId]),
        ],
      );
      expect(mixed.resolvedBuddyLabels(roleRanks: ranks), 'Zoe, Ana');
    });

    test('without an order the labels keep the given order', () {
      expect(dive.resolvedBuddyLabels(), 'Heidi, Jeff, Jolene, Marc');
      expect(dive.resolvedDiveMasterLabels(), 'Rosa, Tom');
    });

    test('the export names keep the given order', () {
      expect(dive.resolvedBuddyNames, 'Heidi, Jeff, Jolene, Marc');
      expect(dive.resolvedDiveMasterNames, 'Rosa, Tom');
    });
  });
}
