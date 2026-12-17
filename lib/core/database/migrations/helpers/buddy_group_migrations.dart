part of '../app_database_migrations.dart';

/// Buddy groups, their members, buddy tags and the Buddies list's saved
/// grouping (v447, issue #5814).
extension BuddyGroupMigrations on AppDatabase {
  /// Idempotent DDL for everything v447 adds, safe from both the v447 rung
  /// and the beforeOpen backstop. Each piece is skipped on a partial
  /// migration-test fixture that lacks its parent table, so a fixture
  /// written for an older rung gains no table whose foreign keys point
  /// nowhere.
  Future<void> _assertBuddyGroupSchema() async {
    Future<bool> has(String table) async => (await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable<String>(table)],
    ).get()).isNotEmpty;
    if (await has('diver_settings')) {
      await _addColumnIfMissing(
        'diver_settings',
        'buddy_list_group_by',
        'TEXT',
      );
    }
    if (!await has('buddies')) return;
    if (await has('divers') && await has('dive_centers')) {
      await Migrator(this).createTable(buddyGroups);
      await Migrator(this).createTable(buddyGroupMembers);
      await customStatement(kCreateBuddyGroupMembersUniqueIndexSql);
      await customStatement(kCreateBuddyGroupMembersBuddyIndexSql);
    }
    if (await has('tags')) {
      await _assertTagScopeColumns();
      await Migrator(this).createTable(buddyTags);
      await assertMediaAndDocumentTagUniqueness(this);
    }
  }
}
