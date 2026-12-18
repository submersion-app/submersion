import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

/// Grouping the Buddies list by buddy group or by tag (issue #5814).
void main() {
  final t = DateTime.utc(2026);

  BuddyWithDiveCount entry(String id) => BuddyWithDiveCount(
    buddy: Buddy(id: id, name: id, createdAt: t, updatedAt: t),
    diveCount: 0,
  );

  BuddyGroup group(String id, String name, {String? center}) => BuddyGroup(
    id: id,
    diverId: 'd1',
    name: name,
    diveCenterId: center,
    createdAt: t,
    updatedAt: t,
  );

  Tag tag(String id, String name, {String? color}) =>
      Tag(id: id, name: name, colorHex: color, createdAt: t, updatedAt: t);

  // Sorted as the list already sorts them: favourites first.
  final sorted = [entry('fav'), entry('ana'), entry('bo'), entry('cy')];

  List<BuddyListRow> build({
    BuddyGroupBy by = BuddyGroupBy.group,
    List<BuddyGroup> groups = const [],
    Map<String, Set<String>> membership = const {},
    Map<String, List<Tag>> tags = const {},
    Set<String> folded = const {},
  }) => buildGroupedBuddyRows(
    sorted: sorted,
    groupBy: by,
    groups: groups,
    membership: membership,
    tagsByBuddy: tags,
    folded: folded,
    noneLabel: 'No group',
  );

  String describe(BuddyListRow row) => switch (row) {
    final BuddyListHeader h => '# ${h.label} (${h.count})',
    final BuddyListEntry e => e.entry.buddy.id,
  };

  test('none returns plain entries in order', () {
    final rows = build(by: BuddyGroupBy.none);
    expect(rows.map(describe), ['fav', 'ana', 'bo', 'cy']);
  });

  test('a buddy in two groups is under both, with distinct row keys', () {
    final rows = build(
      groups: [
        group('g2', 'Staff', center: 'c1'),
        group('g1', 'Club'),
      ],
      membership: {
        'ana': {'g1', 'g2'},
        'fav': {'g2'},
        'bo': {'g1'},
      },
    );
    expect(rows.map(describe), [
      '# Club (2)',
      'ana',
      'bo',
      '# Staff (2)',
      'fav',
      'ana',
      '# No group (1)',
      'cy',
    ]);
    final keys = [
      for (final r in rows)
        if (r is BuddyListEntry) r.rowKey,
    ];
    expect(keys.toSet(), hasLength(keys.length));
  });

  test('a shop group header says so and names no colour', () {
    final rows = build(
      groups: [group('g2', 'Staff', center: 'c1')],
      membership: {
        'ana': {'g2'},
      },
    );
    final header = rows.first as BuddyListHeader;
    expect(header.isShop, isTrue);
    expect(header.key, 'g2');
  });

  test('a folded header keeps its count but lists no one', () {
    final rows = build(
      groups: [group('g1', 'Club')],
      membership: {
        'ana': {'g1'},
        'bo': {'g1'},
      },
      folded: {'g1'},
    );
    expect(rows.map(describe), ['# Club (2)', '# No group (2)', 'fav', 'cy']);
  });

  test('a group with no members still shows, empty', () {
    final rows = build(groups: [group('g1', 'Empty')]);
    expect(rows.map(describe).first, '# Empty (0)');
  });

  test('with no groups everyone is in the none section', () {
    final rows = build();
    expect(rows.map(describe), ['# No group (4)', 'fav', 'ana', 'bo', 'cy']);
  });

  test('grouping by tag orders headers alphabetically and colours them', () {
    final instructor = tag('t1', 'instructor', color: '#FF0000');
    final photo = tag('t2', 'Photographer');
    final rows = build(
      by: BuddyGroupBy.tag,
      tags: {
        'ana': [photo, instructor],
        'cy': [instructor],
      },
    );
    expect(rows.map(describe), [
      '# instructor (2)',
      'ana',
      'cy',
      '# Photographer (1)',
      'ana',
      '# No group (2)',
      'fav',
      'bo',
    ]);
    expect((rows.first as BuddyListHeader).colorHex, '#FF0000');
  });

  test('a buddy\'s row index counts headers and takes the first showing', () {
    final rows = build(
      groups: [group('g1', 'Club'), group('g2', 'Staff')],
      membership: {
        'bo': {'g1', 'g2'},
        'cy': {'g2'},
      },
      folded: {'g1'},
    );
    // Club (folded), Staff, bo, cy, No group, fav, ana.
    expect(groupedRowIndexOf(rows, 'bo'), 2);
    expect(groupedRowIndexOf(rows, 'ana'), 6);
    expect(groupedRowIndexOf(rows, 'nobody'), -1);
  });

  test('a filtered list leaves out groups with no matching buddy', () {
    final rows = buildGroupedBuddyRows(
      sorted: sorted,
      groupBy: BuddyGroupBy.group,
      groups: [group('g1', 'Club'), group('g2', 'Empty')],
      membership: const {
        'ana': {'g1'},
      },
      tagsByBuddy: const {},
      folded: const {},
      noneLabel: 'No group',
      hideEmptyGroups: true,
    );
    expect(rows.map(describe), [
      '# Club (1)',
      'ana',
      '# No group (3)',
      'fav',
      'bo',
      'cy',
    ]);
  });

  test("folding 'No group' leaves 'No tags' open", () {
    final rows = build(
      by: BuddyGroupBy.tag,
      tags: {
        'ana': [tag('t1', 'Instructor')],
      },
      folded: const {buddyNoGroupKey},
    );
    expect(rows.map(describe), [
      '# Instructor (1)',
      'ana',
      '# No group (3)',
      'fav',
      'bo',
      'cy',
    ]);
  });
}
