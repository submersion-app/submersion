import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';

/// Buddy groups (issue #5814), through the repository the Manage groups
/// page uses: a name, the dive centre that makes the group a shop's
/// people, notes, and the buddies in it. Deleting a group takes its
/// memberships and leaves the buddies.
class BuddyGroupWrites extends WritableEntry {
  BuddyGroupWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'buddy_groups';

  @override
  String get table => 'buddy_groups';

  @override
  final Map<String, FieldCodec> fields = const {
    'name': FieldCodec.text(maxLength: buddyGroupNameMaxLength, trim: true),
    'notes': FieldCodec.text(allowBlank: true, trim: true),
    'dive_center_id': FieldCodec.reference('centers', nullable: true),
  };

  @override
  Set<String> get requiredOnCreate => const {'name'};

  /// The group's members, as the group page saves them.
  @override
  final Map<String, RelationSpec> relations = const {
    'member_ids': RelationSpec(refEntity: 'buddies'),
  };

  @override
  Future<Set<String>> currentRelation(String id, String relation) async => {
    ...?(await _r.buddyGroups.getGroup(id))?.memberIds,
  };

  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async => DeleteReach(parts: await countCascaded('buddy_groups', id));

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now().toUtc();
    final group = await _r.buddyGroups.createGroup(
      BuddyGroup(
        id: '',
        diverId: diverId,
        name: values['name']! as String,
        diveCenterId: values['dive_center_id'] as String?,
        notes: values['notes'] as String? ?? '',
        createdAt: now,
        updatedAt: now,
      ),
    );
    return group.id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final current = await _r.buddyGroups.getGroup(id);
    if (current == null) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Buddy group $id no longer exists.',
        details: {'id': id},
      );
    }
    final v = update.values;
    if (v.isNotEmpty) {
      await _r.buddyGroups.updateGroup(
        current.copyWith(
          name: v['name'] as String?,
          notes: v['notes'] as String?,
          diveCenterId: v.containsKey('dive_center_id')
              ? v['dive_center_id'] as String?
              : current.diveCenterId,
        ),
      );
    }
    if (update.relations['member_ids'] case final members?
        when !members.isEmpty) {
      await _r.buddyGroups.setMembers(id, {
        ...current.memberIds.toSet().difference(members.remove),
        ...members.add,
      });
    }
  }

  @override
  Future<void> delete(String id, String? ownerId) =>
      _r.buddyGroups.deleteGroup(id);
}
