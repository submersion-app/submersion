import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/services/buddy_picker_sections.dart';

/// The dive buddy picker leads with the dive centre's people (issue
/// #5814): their groups' sections, each with all its people, then the
/// favourites and everyone else not shown in a group.
void main() {
  final t = DateTime.utc(2026);

  BuddyWithDiveCount entry(String id, {bool favorite = false}) =>
      BuddyWithDiveCount(
        buddy: Buddy(
          id: id,
          name: id,
          isFavorite: favorite,
          createdAt: t,
          updatedAt: t,
        ),
        diveCount: 0,
      );

  BuddyGroup group(String id, String name, List<String> members) => BuddyGroup(
    id: id,
    diverId: 'd1',
    name: name,
    diveCenterId: 'c1',
    memberIds: members,
    createdAt: t,
    updatedAt: t,
  );

  // Already in the picker's order: favourites first.
  final ordered = [
    entry('fav', favorite: true),
    entry('maria', favorite: true),
    entry('ana'),
    entry('bo'),
    entry('javier'),
  ];

  List<String> describe(List<PickerSection> sections) => [
    for (final s in sections)
      switch (s) {
        final PickerGroupSection g =>
          '${g.group.name}${g.folded ? ' (folded)' : ''}: '
              '${g.members.map((e) => e.buddy.id).join(',')}',
        final PickerFavoritesSection f =>
          'favorites: ${f.entries.map((e) => e.buddy.id).join(',')}',
        final PickerAllSection a =>
          'all: ${a.entries.map((e) => e.buddy.id).join(',')}',
      },
  ];

  List<PickerSection> build({
    List<BuddyGroup> linked = const [],
    Set<String> folded = const {},
    bool searching = false,
  }) => buildBuddyPickerSections(
    ordered: ordered,
    linkedGroups: linked,
    foldedGroupIds: folded,
    searching: searching,
  );

  test('no linked group gives today\'s favourites then everyone', () {
    expect(describe(build()), ['favorites: fav,maria', 'all: ana,bo,javier']);
  });

  test('shop sections come first, then favourites, then the rest', () {
    expect(
      describe(
        build(
          linked: [
            group('g1', 'Staff', ['javier', 'bo']),
          ],
        ),
      ),
      ['Staff: bo,javier', 'favorites: fav,maria', 'all: ana'],
    );
  });

  test('favourite in a linked group shows only in the group section', () {
    expect(
      describe(
        build(
          linked: [
            group('g1', 'Staff', ['maria', 'ana']),
          ],
        ),
      ),
      ['Staff: maria,ana', 'favorites: fav', 'all: bo,javier'],
    );
  });

  // A buddy belongs to as many groups as the diver likes; each of the
  // shop's groups lists all its people, so a group's count is its size.
  test('a buddy in two linked groups shows under each', () {
    expect(
      describe(
        build(
          linked: [
            group('g1', 'Staff', ['bo', 'javier']),
            group('g2', 'Tuesday crew', ['bo', 'ana']),
          ],
        ),
      ),
      [
        'Staff: bo,javier',
        'Tuesday crew: ana,bo',
        'favorites: fav,maria',
        'all: ',
      ],
    );
  });

  test('a group whose people are all in an earlier one still shows', () {
    expect(
      describe(
        build(
          linked: [
            group('g1', 'Staff', ['bo', 'javier']),
            group('g2', 'Instructors', ['javier']),
          ],
        ),
      ),
      [
        'Staff: bo,javier',
        'Instructors: javier',
        'favorites: fav,maria',
        'all: ana',
      ],
    );
  });

  test('a folded section keeps its header but lists no one', () {
    final sections = build(
      linked: [
        group('g1', 'Staff', ['bo']),
      ],
      folded: {'g1'},
    );
    expect(describe(sections), [
      'Staff (folded): bo',
      'favorites: fav,maria',
      'all: ana,javier',
    ]);
  });

  test('a linked group with none of these buddies is left out', () {
    expect(
      describe(
        build(
          linked: [
            group('g1', 'Staff', ['gone']),
          ],
        ),
      ),
      ['favorites: fav,maria', 'all: ana,bo,javier'],
    );
  });

  test('searching flattens shop sections', () {
    expect(
      describe(
        build(
          linked: [
            group('g1', 'Staff', ['bo']),
          ],
          searching: true,
        ),
      ),
      ['favorites: fav,maria', 'all: ana,bo,javier'],
    );
  });

  // The Last Dive order is one list, newest first (issue #6026): neither a
  // favourite nor the shop's people may come before whoever dived last.
  test('flat keeps the given order in one section', () {
    final sections = buildBuddyPickerSections(
      ordered: [entry('ana'), entry('maria', favorite: true), entry('bo')],
      linkedGroups: [
        group('g1', 'Staff', ['bo']),
      ],
      foldedGroupIds: const {'g1'},
      searching: false,
      flat: true,
    );
    expect(describe(sections), ['all: ana,maria,bo']);
  });
}
