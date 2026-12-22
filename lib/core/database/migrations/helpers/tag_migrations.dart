part of '../app_database_migrations.dart';

/// Tags and dive types.
extension TagMigrations on AppDatabase {
  /// Idempotent DDL for the v173 dive_types.short_name column: an optional
  /// abbreviation a diver can set on a custom dive type (built-ins use the
  /// fixed translated abbreviation in builtInDiveTypeShortName instead).
  /// Called from the v173 onUpgrade step and the beforeOpen backstop,
  /// matching the _assertTripReturnFlightColumn pattern so a schema-version
  /// collision cannot strand a database without it. Self-guarding when the
  /// table is absent (minimal migration-test fixtures).
  Future<void> _assertDiveTypeShortNameColumn() async {
    final cols = await customSelect("PRAGMA table_info('dive_types')").get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (names.contains('short_name')) return;
    await customStatement('ALTER TABLE dive_types ADD COLUMN short_name TEXT');
  }

  /// Idempotent DDL for the tag scope flags: dives and sites (v217, issue
  /// #1765), equipment (v219, issue #1942), media and documents (v309, issue
  /// #1970), and dive centres (v414, issue #5286). Existing tags are dive
  /// tags; none applies anywhere else until the diver says so.
  Future<void> _assertTagScopeColumns() async {
    final cols = await customSelect("PRAGMA table_info('tags')").get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('applies_to_dives')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_dives '
        'INTEGER NOT NULL DEFAULT 1 CHECK (applies_to_dives IN (0, 1))',
      );
    }
    if (!names.contains('applies_to_sites')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_sites '
        'INTEGER NOT NULL DEFAULT 0 CHECK (applies_to_sites IN (0, 1))',
      );
    }
    if (!names.contains('applies_to_equipment')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_equipment '
        'INTEGER NOT NULL DEFAULT 0 CHECK (applies_to_equipment IN (0, 1))',
      );
    }
    if (!names.contains('applies_to_media')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_media '
        'INTEGER NOT NULL DEFAULT 0 CHECK (applies_to_media IN (0, 1))',
      );
    }
    if (!names.contains('applies_to_documents')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_documents '
        'INTEGER NOT NULL DEFAULT 0 CHECK (applies_to_documents IN (0, 1))',
      );
    }
    if (!names.contains('applies_to_centers')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_centers '
        'INTEGER NOT NULL DEFAULT 0 CHECK (applies_to_centers IN (0, 1))',
      );
    }
    if (!names.contains('applies_to_buddies')) {
      await customStatement(
        'ALTER TABLE tags ADD COLUMN applies_to_buddies '
        'INTEGER NOT NULL DEFAULT 0 CHECK (applies_to_buddies IN (0, 1))',
      );
    }
  }

  /// Idempotent creation of the v309 media and document tag schema (issue
  /// #1970): the `media_tags` and `document_tags` junctions and their unique
  /// indexes. Called from the v309 rung and the beforeOpen backstop.
  ///
  /// Each junction is skipped on a partial migration-test fixture that lacks
  /// its parent table or `tags`, so a fixture written for an older rung does
  /// not gain a junction whose foreign keys point nowhere.
  Future<void> _assertMediaAndDocumentTagSchema() async {
    Future<bool> has(String table) async => (await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable<String>(table)],
    ).get()).isNotEmpty;
    if (!await has('tags')) return;
    if (await has('media')) await Migrator(this).createTable(mediaTags);
    if (await has('documents')) {
      await Migrator(this).createTable(documentTags);
    }
    await assertMediaAndDocumentTagUniqueness(this);
  }

  /// Idempotent DDL for the v174 dive_types.show_in_detail_header and
  /// dive_types.show_in_list_view columns: per-type toggles for which
  /// badge rows a diver's types appear in (issue #1269 follow-up). Both
  /// default to shown (1) so existing dives keep their current badges.
  /// Called from the v174 onUpgrade step and the beforeOpen backstop,
  /// matching the _assertDiveTypeShortNameColumn pattern so a schema-version
  /// collision cannot strand a database without them. Self-guarding when the
  /// table is absent (minimal migration-test fixtures).
  Future<void> _assertDiveTypeVisibilityColumns() async {
    final cols = await customSelect("PRAGMA table_info('dive_types')").get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('show_in_detail_header')) {
      await customStatement(
        'ALTER TABLE dive_types ADD COLUMN show_in_detail_header '
        'INTEGER NOT NULL DEFAULT 1 CHECK (show_in_detail_header IN (0, 1))',
      );
    }
    if (!names.contains('show_in_list_view')) {
      await customStatement(
        'ALTER TABLE dive_types ADD COLUMN show_in_list_view '
        'INTEGER NOT NULL DEFAULT 1 CHECK (show_in_list_view IN (0, 1))',
      );
    }
  }
}
