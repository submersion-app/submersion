part of 'write_planner.dart';

/// [id] read through [reader] as [diverId] sees it, or an empty document when
/// it has gone. Top level, so a marker that reads again at apply holds the
/// reader and not the preview pass, whose database a plan must not keep
/// alive (see [WritePlan.previewedOn]).
Future<Map<String, Object?>> _readDocument(
  RecordEntry reader,
  String id,
  String diverId,
) async =>
    (await reader.read([
      id,
    ], RecordLoad(include: const {}, diverId: diverId)))[id] ??
    const {};

/// What [stored] holds that [read] does not, as text: the data an entry adds
/// to a plain read, such as a cylinder config's cylinders.
String _storedExtras(Map<String, Object?> read, Map<String, Object?> stored) =>
    jsonEncode({
      for (final MapEntry(:key, :value) in stored.entries)
        if (!read.containsKey(key)) key: value,
    });

/// Whether [table] still holds [id], read from the current database for the
/// same reason.
Future<String> _presence(String table, String id) async {
  final row = await DatabaseService.instance.database
      .customSelect(
        'SELECT 1 FROM $table WHERE id = ?',
        variables: [Variable.withString(id)],
      )
      .getSingleOrNull();
  return row == null ? 'gone' : 'present';
}

/// How a preview treats a child entry, such as a tank, which takes its
/// owner and version from the record it belongs to, and how it checks the
/// references a change sets.
extension _ChildRules on _Pass {
  /// Reads `id`, `diver_id`, `updated_at` and `parent_id` of [entry]'s rows,
  /// aliased `r`. A child's owner and version are its parent's.
  Future<String> _rowSelect(WritableEntry entry) async {
    final parent = entry.parent;
    if (parent == null) {
      // A record no diver owns, such as a species, has no owner column, and
      // one with no version column is marked by its document instead.
      final columns = await _columnsOf(entry.table);
      final owner = columns.contains(entry.ownerColumn)
          ? '${entry.ownerOf('r')} AS diver_id'
          : 'NULL AS diver_id';
      final version = columns.contains('updated_at')
          ? 'r.updated_at'
          : '0 AS updated_at';
      return 'SELECT r.id, $owner, $version, NULL AS parent_id '
          'FROM ${entry.table} r';
    }
    final (:joins, :owner) = _ancestors(entry);
    return 'SELECT r.id, $owner AS diver_id, p.updated_at, r.${parent.column} '
        'AS parent_id FROM ${entry.table} r JOIN ${_parentTable(entry)} p '
        'ON p.id = r.${parent.column}$joins';
  }

  /// The rows [_rowSelect] would read for those of [ids] that are records
  /// with no row yet ([WritableEntry.unstoredParents]).
  Future<Map<String, _Row>> _unstoredRows(
    WritableEntry entry,
    Set<String> ids,
  ) async {
    final parents = await entry.unstoredParents(ids);
    if (parents.isEmpty) return const {};
    final (:joins, :owner) = _ancestors(entry);
    final found = <String, _Row>{};
    for (final MapEntry(key: id, value: parentId) in parents.entries) {
      final row = await db
          .customSelect(
            'SELECT $owner AS diver_id, p.updated_at '
            'FROM ${_parentTable(entry)} p$joins WHERE p.id = ?',
            variables: [Variable.withString(parentId)],
          )
          .getSingleOrNull();
      if (row == null) continue;
      found[id] = (
        ownerId: row.readNullable<String>('diver_id'),
        updatedAt: row.read<int>('updated_at'),
        parentId: parentId,
      );
    }
    return found;
  }

  /// The joins from [entry]'s parent, aliased `p`, up to the record that
  /// holds the owner, and the owner's column there: on `p` itself for a
  /// child of a record of its own, on a grandparent for a child of a child,
  /// such as a fill on a trip's cylinder.
  ({String joins, String owner}) _ancestors(WritableEntry entry) {
    var joins = '';
    var alias = 'p';
    var up = writes.named(entry.parent!.entity)!;
    for (var level = 0; up.parent != null; level++) {
      final grand = up.parent!;
      final next = 'g$level';
      joins +=
          ' JOIN ${writes.named(grand.entity)!.table} $next '
          'ON $next.id = $alias.${grand.column}';
      alias = next;
      up = writes.named(grand.entity)!;
    }
    return (joins: joins, owner: up.ownerOf(alias));
  }

  String _parentTable(WritableEntry entry) =>
      writes.named(entry.parent!.entity)!.table;

  /// Who a create belongs to. A record of its own takes the profile the set
  /// names, or the active one. A child takes its parent's owner, and a
  /// profile the set names must be that one. [diverId] is null only when
  /// [block] is set.
  Future<({String? diverId, String? parentId, PlanBlock? block})> _owner(
    CreateOp op,
    WritableEntry entry,
    Map<String, Object?> values,
  ) async {
    final parent = entry.parent;
    if (parent == null) {
      return (
        diverId: await resolveDiver(op.diverId),
        parentId: null,
        block: null,
      );
    }
    final parentId = values[parent.field]! as String;
    ({String? diverId, String? parentId, PlanBlock? block}) blocked(
      BlockReason reason,
      String detail,
    ) => (diverId: null, parentId: parentId, block: PlanBlock(reason, detail));
    if (_deleted.contains((parent.entity, parentId))) {
      return blocked(
        BlockReason.referenceDeleted,
        '${parent.field} refers to $parentId, which this set deletes.',
      );
    }
    final table = _parentTable(entry);
    final (:joins, :owner) = _ancestors(entry);
    final row = await db
        .customSelect(
          'SELECT $owner AS diver_id FROM $table p$joins '
          'WHERE p.id = ?',
          variables: [Variable.withString(parentId)],
        )
        .getSingleOrNull();
    if (row == null) {
      return blocked(
        BlockReason.unknownReference,
        '${parent.field}: nothing has the id $parentId.',
      );
    }
    // A parent with no owner, as an old dive can be, takes the one named.
    final ownerId = row.readNullable<String>('diver_id');
    if (ownerId != null && op.diverId != null && op.diverId != ownerId) {
      return blocked(
        BlockReason.invalidValue,
        'A ${op.entity} record belongs to the profile of its ${parent.entity} '
        'record, here $ownerId. Leave diver_id out or name that profile.',
      );
    }
    // A parent deleted after the preview refuses the plan.
    await _markReference(table, parentId);
    return (
      diverId: ownerId ?? await resolveDiver(op.diverId),
      parentId: parentId,
      block: null,
    );
  }

  /// What apply compares with the record as the preview read it. A child has
  /// no version of its own, so its parent's stands in, and the child's own
  /// document is compared too: a merge can change the child row alone.
  Future<RecordMarker> _marker(
    WritableEntry entry,
    String id,
    _Row row,
    Map<String, Object?> document, {
    Map<String, Set<String>> relations = const {},
    required String footprint,
    required Future<String> Function() readFootprint,
  }) async {
    Future<Set<String>> readRelation(String relation) =>
        entry.currentRelation(id, relation);
    if (entry.parent == null && !await _versioned(entry.table)) {
      // No version to compare, so the record's own document is the marker,
      // as a child's is.
      final reader = records.named(entry.name);
      final diverId = row.ownerId ?? await resolveDiver(null);
      return RecordMarker(
        table: entry.table,
        id: id,
        updatedAt: null,
        versioned: false,
        relations: relations,
        readRelation: readRelation,
        footprint: '$footprint ${jsonEncode(document)}',
        readFootprint: () async {
          final now = await _readDocument(reader, id, diverId);
          return '${await readFootprint()} ${jsonEncode(now)}';
        },
      );
    }
    if (entry.parent == null) {
      return RecordMarker(
        table: entry.table,
        id: id,
        updatedAt: row.updatedAt,
        relations: relations,
        readRelation: readRelation,
        footprint: footprint,
        readFootprint: readFootprint,
      );
    }
    final reader = records.named(entry.name);
    final diverId = row.ownerId ?? await resolveDiver(null);
    return RecordMarker(
      table: _parentTable(entry),
      id: row.parentId!,
      updatedAt: row.updatedAt,
      relations: relations,
      readRelation: readRelation,
      footprint: '$footprint ${jsonEncode(document)}',
      readFootprint: () async {
        final now = await _readDocument(reader, id, diverId);
        return '${await readFootprint()} ${jsonEncode(now)}';
      },
    );
  }

  /// What a diver knows a child's parent by, and the parent's date, so a
  /// plan says which dive a tank change is on. Both null for a record of its
  /// own.
  Future<({String? title, String? date})> _parentContext(
    WritableEntry entry,
    String? parentId,
    String? ownerId,
  ) async {
    final parent = entry.parent;
    if (parent == null || parentId == null) return (title: null, date: null);
    final document = await _readDocument(
      records.named(parent.entity),
      parentId,
      ownerId ?? await resolveDiver(null),
    );
    return (
      title: writes.named(parent.entity)?.titleOf(document),
      date: document['date_time'] as String?,
    );
  }

  /// The names of the records [fields]' references point at, by id, so a
  /// diver reads a dive's or a species' name rather than its id.
  Future<Map<String, String>> _referenceNames(
    WritableEntry entry,
    Map<String, FieldChange> fields,
    String? ownerId, {
    String? viewerId,
  }) async {
    final names = <String, String>{};
    for (final MapEntry(:key, :value) in fields.entries) {
      final (refEntity, ids) = switch (entry.fields[key]) {
        ReferenceCodec(:final refEntity) => (
          refEntity,
          {value.oldValue, value.newValue},
        ),
        ReferenceListCodec(:final refEntity) => (
          refEntity,
          {..._listed(value.oldValue), ..._listed(value.newValue)},
        ),
        _ => (null, const <Object?>{}),
      };
      if (refEntity == null) continue;
      final viewer = entry.viewerReferences.contains(key) ? viewerId : null;
      for (final id in ids.whereType<String>()) {
        final owned = await _readDocument(
          records.named(refEntity),
          id,
          ownerId ?? await resolveDiver(null),
        );
        final document = owned.isEmpty && viewer != null
            ? await _readDocument(records.named(refEntity), id, viewer)
            : owned;
        final name =
            writes.named(refEntity)?.titleOf(document) ??
            document['name'] as String? ??
            document['common_name'] as String?;
        if (name != null) names[id] = name;
      }
    }
    return names;
  }

  /// Blocks a change to a child whose parent the set deletes, as the delete
  /// takes the child with it. True when it blocked.
  bool _orphaned(ChangeOp op, WritableEntry entry, _Row row, ChangeKind kind) {
    final parent = entry.parent;
    if (parent == null || !_deleted.contains((parent.entity, row.parentId))) {
      return false;
    }
    _add(
      op,
      entry,
      kind: kind,
      id: switch (op) {
        UpdateOp(:final id) || DeleteOp(:final id) => id,
        CreateOp() => null,
      },
      parentId: row.parentId,
      block: PlanBlock(
        BlockReason.referenceDeleted,
        'This set deletes ${parent.entity} ${row.parentId}, which takes this '
        'record with it.',
      ),
    );
    return true;
  }

  /// A block when a [kind] change of [entry] writes its parent and the set
  /// also updates the same fields of that parent.
  PlanBlock? _parentWritten(
    WritableEntry entry,
    String? parentId,
    ChangeKind kind,
  ) {
    final parent = entry.parent;
    final named = _updatedFields[(parent?.entity, parentId)];
    if (parent == null ||
        !entry.writesParent.contains(kind) ||
        named == null ||
        named.intersection(entry.parentFieldsWritten).isEmpty) {
      return null;
    }
    return PlanBlock(
      BlockReason.referenceChanged,
      'This ${kind.name} also writes ${parent.entity} $parentId, which '
      'another operation in this set changes. Put them in sets of their '
      'own.',
    );
  }

  /// A block when an update changes a field only a create may set.
  PlanBlock? _fixed(WritableEntry entry, _Parsed parsed) {
    final fixed = [
      for (final key in {?entry.parent?.field, ...entry.createOnly})
        if (parsed.changes.containsKey(key)) key,
    ];
    if (fixed.isEmpty) return null;
    return PlanBlock(
      BlockReason.notPermitted,
      '${fixed.join(', ')} cannot change once a ${entry.name} record exists. '
      'Delete it and create another.',
    );
  }

  /// The references a change sets, other than a child's parent, which is
  /// checked when its owner is worked out. An id a list in [document]
  /// already holds is no new reference, so it may stay.
  Iterable<({String key, String refEntity, String id})> _fieldRefs(
    WritableEntry entry,
    Map<String, Object?> values,
    Map<String, Object?> document,
  ) sync* {
    for (final MapEntry(:key, :value) in values.entries) {
      final codec = entry.fields[key];
      if (codec is ReferenceCodec &&
          value is String &&
          key != entry.parent?.field) {
        yield (key: key, refEntity: codec.refEntity, id: value);
      } else if (codec is ReferenceListCodec) {
        final held = _listed(document[key]).toSet();
        for (final id in _listed(codec.wire(value))) {
          if (id is String && !held.contains(id)) {
            yield (key: key, refEntity: codec.refEntity, id: id);
          }
        }
      }
    }
  }

  static List<Object?> _listed(Object? value) =>
      value is List ? value : const [];

  /// Checks each reference a change sets, as a relation's links are checked.
  /// One of [WritableEntry.viewerReferences] may also be what [viewerId]
  /// sees.
  Future<PlanBlock?> _checkFieldRefs(
    WritableEntry entry,
    Map<String, Object?> values,
    String? ownerId, {
    Map<String, Object?> document = const {},
    String? viewerId,
  }) async {
    for (final ref in _fieldRefs(entry, values, document)) {
      final byViewer =
          viewerId != null &&
          entry.viewerReferences.contains(ref.key) &&
          await _sees(viewerId, ref.refEntity, ref.id);
      final block = await _checkRefs(ref.key, ref.refEntity, {
        ref.id,
      }, byViewer ? viewerId : ownerId);
      if (block != null) return block;
    }
    return null;
  }

  /// The profile in use when [op] sets one of
  /// [WritableEntry.viewerReferences] on another's record, shared with it;
  /// null for its own record, one with no owner, or one it does not see.
  Future<String?> _viewerOf(
    UpdateOp op,
    WritableEntry entry,
    String? ownerId,
  ) async {
    if (ownerId == null) return null;
    if (!entry.viewerReferences.any(op.fields.containsKey)) return null;
    final active = await resolveDiver(null);
    if (active == ownerId) return null;
    return await _sees(active, entry.name, op.id) ? active : null;
  }

  Future<bool> _sees(String diverId, String entity, String id) async =>
      (await RecordReader(
        db,
      ).visibleIds(records.named(entity), [id], diverId)).isNotEmpty;

  Future<void> _markFieldRefs(
    WritableEntry entry,
    Map<String, Object?> values, {
    Map<String, Object?> document = const {},
  }) async {
    for (final ref in _fieldRefs(entry, values, document)) {
      await _markReference(records.named(ref.refEntity).table, ref.id);
    }
  }
}
