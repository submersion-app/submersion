/// The rows of [table] linked to a catalogue record whose answers remember
/// nothing usable of it (issue #5218), as the catalogue catch-ups select
/// them: one query, so a database whose links are all seeded costs no more.
///
/// An entry counts as remembered only in the shape the answers decode: an
/// object of values under `v` and a readable date under `at`. Answers that
/// are not JSON, or an entry the decoder would drop, select the row, so it
/// is seeded again. Selects [columns], ordered by id.
String unseededCatalogueLinksSql(String table, {String columns = 'id'}) {
  const entry = r"""'$.seen."' || catalogue_id || '"'""";
  return '''
SELECT $columns FROM $table
WHERE catalogue_id IS NOT NULL
  AND NOT COALESCE(
    CASE WHEN json_valid(catalogue_answers) THEN
      COALESCE(json_type(catalogue_answers, $entry || '.v'), '') = 'object'
      AND datetime(json_extract(catalogue_answers, $entry || '.at'))
          IS NOT NULL
    END,
    0)
ORDER BY id
''';
}
