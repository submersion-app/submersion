import 'dart:async';

import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';

/// An in-memory [BuddyGroupRepository] for widget tests (issue #5814), so a
/// page can create, edit and delete groups through the real providers
/// without a database.
class FakeBuddyGroupRepository implements BuddyGroupRepository {
  FakeBuddyGroupRepository([List<BuddyGroup> groups = const []]) {
    for (final g in groups) {
      _groups[g.id] = g;
    }
  }

  final Map<String, BuddyGroup> _groups = {};

  /// How long a create takes, so a test can tap twice while one is running.
  Duration createDelay = Duration.zero;

  /// Makes every write throw, as a locked database would.
  bool failWrites = false;
  final _changes = StreamController<void>.broadcast();
  var _nextId = 0;

  List<BuddyGroup> get all => _groups.values.toList();

  void _changed() => _changes.add(null);

  List<BuddyGroup> _sorted(Iterable<BuddyGroup> groups) =>
      groups.toList()..sort((a, b) => a.name.compareTo(b.name));

  @override
  Stream<void> watchChanges() => _changes.stream;

  @override
  Future<List<BuddyGroup>> getGroups({required String diverId}) async =>
      _sorted(_groups.values.where((g) => g.diverId == diverId));

  @override
  Future<BuddyGroup?> getGroup(String id, {String? diverId}) async {
    final g = _groups[id];
    return diverId == null || g?.diverId == diverId ? g : null;
  }

  @override
  Future<List<BuddyGroup>> groupsForBuddy(
    String buddyId, {
    required String diverId,
  }) async => _sorted(
    _groups.values.where(
      (g) => g.diverId == diverId && g.memberIds.contains(buddyId),
    ),
  );

  @override
  Future<List<String>> groupIdsContainingBuddy(String buddyId) async => [
    for (final g in _groups.values)
      if (g.memberIds.contains(buddyId)) g.id,
  ];

  @override
  Future<List<BuddyGroup>> groupsForCenter(
    String diveCenterId, {
    required String diverId,
  }) async => _sorted(
    _groups.values.where(
      (g) => g.diverId == diverId && g.diveCenterId == diveCenterId,
    ),
  );

  /// The fake holds no buddies, so each member is named by its id.
  @override
  Future<List<({String id, String name, String? nameSuffix})>> memberNames(
    String groupId,
  ) async => [
    for (final id in _groups[groupId]?.memberIds ?? const <String>[])
      (id: id, name: id, nameSuffix: null),
  ];

  @override
  Future<Map<String, Set<String>>> membershipByBuddy({
    required String diverId,
  }) async {
    final map = <String, Set<String>>{};
    for (final g in _groups.values.where((g) => g.diverId == diverId)) {
      for (final b in g.memberIds) {
        (map[b] ??= {}).add(g.id);
      }
    }
    return map;
  }

  @override
  Future<BuddyGroup> createGroup(BuddyGroup group) async {
    if (failWrites) throw StateError('write failed');
    await Future<void>.delayed(createDelay);
    final id = group.id.isEmpty ? 'new-${_nextId++}' : group.id;
    final created = group.copyWith(id: id, name: group.name.trim());
    _groups[id] = created;
    _changed();
    return created;
  }

  @override
  Future<void> updateGroup(BuddyGroup group) async {
    final stored = _groups[group.id];
    if (stored == null) throw StateError('Buddy group ${group.id} is gone');
    _groups[group.id] = group.copyWith(memberIds: stored.memberIds);
    _changed();
  }

  @override
  Future<void> deleteGroup(String id) async {
    _groups.remove(id);
    _changed();
  }

  @override
  Future<void> setMembers(String groupId, Set<String> buddyIds) async {
    _groups[groupId] = _groups[groupId]!.copyWith(memberIds: buddyIds.toList());
    _changed();
  }

  @override
  Future<void> addBuddyToGroup(String groupId, String buddyId) async {
    final g = _groups[groupId]!;
    if (!g.memberIds.contains(buddyId)) {
      await setMembers(groupId, {...g.memberIds, buddyId});
    }
  }

  @override
  Future<void> removeBuddyFromGroup(String groupId, String buddyId) =>
      setMembers(groupId, {..._groups[groupId]!.memberIds}..remove(buddyId));
}
