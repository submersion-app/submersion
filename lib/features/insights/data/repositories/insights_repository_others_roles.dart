part of 'insights_repository.dart';

/// The Roles of others card (issue #5581), kept beside the repository so the
/// main file does not grow further; a part shares its scope helpers.
extension InsightsRepositoryOthersRoles on InsightsRepository {
  /// The roles the other people on the dives in scope held: per role, the
  /// dives on which someone held it and who did. Each person's roles on a
  /// dive are read in Dart by [aggregateOthersRoles] from the scalar
  /// `dive_buddies.role` and the `dive_buddy_roles` junction, the rule the
  /// dive detail uses, so the card never disagrees with a dive's page. A
  /// role id with no `dive_roles` row, or another diver's custom role
  /// (`diveRoleVisibleSql`'s rule), is not counted, as on My role.
  Future<List<OthersRoleStat>> getOthersRoleStats({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      List<Variable<Object>> variables() => [
        for (final p in [?diverId, ...df.params]) Variable(p),
      ];

      final linkQuery = _db.customSelect('''
        SELECT db.dive_id, db.buddy_id, db.role, b.name,
          d.diver_id AS dive_diver_id
        FROM dive_buddies db
        JOIN dives d ON d.id = db.dive_id
        JOIN buddies b ON b.id = db.buddy_id
        WHERE 1=1 $diverFilter ${df.clause}
        ORDER BY db.dive_id, db.rowid
        ''', variables: variables()).get();
      final junctionQuery = _db.customSelect('''
        SELECT r.dive_id, r.buddy_id, r.role_id
        FROM dive_buddy_roles r
        JOIN dives d ON d.id = r.dive_id
        WHERE 1=1 $diverFilter ${df.clause}
        ''', variables: variables()).get();
      final roleQuery = _db.select(_db.diveRoles).get();

      // Independent reads: issue them together.
      final (linkRows, junctionRows, roleRows) = await (
        linkQuery,
        junctionQuery,
        roleQuery,
      ).wait;

      final rolesById = {for (final r in roleRows) r.id: r};
      bool isVisible(String roleId, String? diveDiverId) {
        final role = rolesById[roleId];
        if (role == null) return false;
        return role.isBuiltIn ||
            role.diverId == null ||
            diveDiverId == null ||
            role.diverId == diveDiverId;
      }

      return aggregateOthersRoles(
        links: [
          for (final row in linkRows)
            OthersRoleLink(
              diveId: row.read<String>('dive_id'),
              buddyId: row.read<String>('buddy_id'),
              buddyName: row.read<String>('name'),
              scalarRole: row.readNullable<String>('role'),
              diveDiverId: row.readNullable<String>('dive_diver_id'),
            ),
        ],
        junction: [
          for (final row in junctionRows)
            (
              diveId: row.read<String>('dive_id'),
              buddyId: row.read<String>('buddy_id'),
              roleId: row.read<String>('role_id'),
            ),
        ],
        isVisible: isVisible,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get the roles of others',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
