import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';

/// The bulk edits that add and remove a dive's buddies, each new one as
/// Buddy, leaving the role of one who stays.
Future<List<BuddiesOp>> buddyOps(
  RecordRepositories r,
  RelationDelta delta,
) async {
  final role = await _buddyRole(r);
  Future<List<BuddyWithRole>> withRole(Set<String> ids) async => [
    for (final id in ids)
      BuddyWithRole(buddy: await _buddy(r, id), roles: [role]),
  ];
  return [
    if (delta.add.isNotEmpty)
      BuddiesOp(
        mode: BulkCollectionMode.add,
        buddies: await withRole(delta.add),
        overwriteRole: false,
      ),
    if (delta.remove.isNotEmpty)
      BuddiesOp(
        mode: BulkCollectionMode.remove,
        buddies: await withRole(delta.remove),
      ),
  ];
}

Future<Buddy> _buddy(RecordRepositories r, String id) async {
  final buddy = await r.buddies.getBuddyById(id);
  if (buddy != null) return buddy;
  throw AgentToolException(
    AgentToolErrorCode.writeRefused,
    'Buddy $id no longer exists.',
    details: {'id': id},
  );
}

Future<DiveRole> _buddyRole(RecordRepositories r) async {
  final roles = await r.diveRoles.getAllDiveRoles();
  return roles.firstWhere((role) => role.id == DiveRole.buddyId);
}
