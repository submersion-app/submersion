import 'package:drift/drift.dart' show QueryRow, Value, Variable;

import 'package:submersion/core/database/database.dart' show BuddiesCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/merge_reach.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;
import 'package:submersion/features/documents/domain/entities/document.dart'
    show DocumentOwner, DocumentOwnerKind;

class BuddyWrites extends WritableEntry {
  BuddyWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'buddies';

  @override
  String get table => 'buddies';

  @override
  final Map<String, FieldCodec> fields = const {
    'name': FieldCodec.text(maxLength: 200),
    // Tells same-named buddies apart; never part of the name (#5795).
    'name_suffix': FieldCodec.text(maxLength: 60, nullable: true, trim: true),
    'email': FieldCodec.text(maxLength: 320, nullable: true),
    'phone': FieldCodec.text(maxLength: 60, nullable: true),
    // The code is the repository's to derive from the text (issue #4457).
    'country': FieldCodec.text(maxLength: 100, nullable: true),
    'social_handle': FieldCodec.text(maxLength: 200, nullable: true),
    'notes': FieldCodec.text(allowBlank: true),
    'is_favorite': FieldCodec.flag(),
    'excluded_from_rankings': FieldCodec.flag(),
  };

  @override
  Set<String> get requiredOnCreate => const {'name'};

  /// The buddy's tags (issue #5814), as the buddy page saves them.
  @override
  final Map<String, RelationSpec> relations = const {
    'tags': RelationSpec(refEntity: 'tags'),
  };

  @override
  Future<Set<String>> currentRelation(String id, String relation) async => {
    for (final t in await _r.buddyTags.getTagsFor(id)) t.id,
  };

  /// A block for a tag the buddy page would not offer: one not used for
  /// buddies, as the centre writes refuse a tag not used for centres.
  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    final added = check.relations['tags']?.add ?? const <String>{};
    if (added.isEmpty) return null;
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT id, applies_to_buddies FROM tags WHERE id IN '
          '(${List.filled(added.length, '?').join(', ')})',
          variables: [for (final id in added) Variable.withString(id)],
        )
        .get();
    // A change earlier in the set to a tag's scopes is what the link meets.
    bool forBuddies(QueryRow row) => switch (check.soFar.values[(
      'tags',
      row.read<String>('id'),
    )]?['scopes']) {
      final String scopes => scopes.split(',').contains('buddies'),
      _ => row.read<bool>('applies_to_buddies'),
    };
    final other = [
      for (final row in rows)
        if (!forBuddies(row)) row.read<String>('id'),
    ];
    if (other.isEmpty) return null;
    return PlanBlock(
      BlockReason.invalidValue,
      'tags: ${other.join(', ')} is not used for buddies. Add buddies to its '
      'scopes first.',
    );
  }

  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async {
    final documents = await countDocuments(await deletedDocumentOwners(id));
    // A dive the set deletes goes, rather than losing its buddy.
    final dives = [...?alongside['dives']];
    return DeleteReach(
      linkedDives: await countDivesByOwner(
        'SELECT d.diver_id AS owner, COUNT(*) AS n FROM dive_buddies l '
        'JOIN dives d ON d.id = l.dive_id WHERE l.buddy_id = ?1 '
        'AND d.id NOT IN (${marksFrom2(dives.length)}) GROUP BY d.diver_id',
        id,
        dives,
      ),
      records: {
        ...await countOwned({'certifications': 'buddy_id'}, id),
        if (documents > 0) 'documents': documents,
      },
      parts: await countCascaded(
        'buddies',
        id,
        except: const {'certifications', 'dive_buddies'},
      ),
      unlinked: await countUnlinked('buddies', id, except: const {'documents'}),
    );
  }

  @override
  Future<List<DocumentOwner>> deletedDocumentOwners(String id) async => [
    DocumentOwner(DocumentOwnerKind.buddy, id),
    for (final cert in await _r.certifications.getCertificationMetadataByBuddy(
      id,
    ))
      DocumentOwner(DocumentOwnerKind.certification, cert.id),
  ];

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now();
    final buddy = await _r.buddies.createBuddy(
      domain.Buddy(
        id: '',
        diverId: diverId,
        name: values['name']! as String,
        nameSuffix: values['name_suffix'] as String?,
        email: values['email'] as String?,
        phone: values['phone'] as String?,
        country: values['country'] as String?,
        socialHandle: values['social_handle'] as String?,
        notes: values['notes'] as String? ?? '',
        isFavorite: values['is_favorite'] as bool? ?? false,
        excludedFromRankings:
            values['excluded_from_rankings'] as bool? ?? false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return buddy.id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final v = update.values;
    Value<T> field<T>(String key) =>
        v.containsKey(key) ? Value(v[key] as T) : const Value.absent();
    // Tags as the buddy page saves them, the whole list at once.
    if (update.relations['tags'] case final tags? when !tags.isEmpty) {
      final now = await currentRelation(id, 'tags');
      await _r.buddyTags.replaceTags(id, [
        ...now.difference(tags.remove),
        ...tags.add,
      ]);
    }
    if (v.isEmpty) return;
    await _r.buddies.updateFields(
      id,
      BuddiesCompanion(
        name: field('name'),
        nameSuffix: v.containsKey('name_suffix')
            ? Value(
                domain.Buddy.normalizeNameSuffix(v['name_suffix'] as String?),
              )
            : const Value.absent(),
        email: field('email'),
        phone: field('phone'),
        country: field('country'),
        socialHandle: field('social_handle'),
        notes: field('notes'),
        isFavorite: field('is_favorite'),
        excludedFromRankings: field('excluded_from_rankings'),
      ),
    );
  }

  @override
  Future<void> delete(String id, String? ownerId) => _r.buddies.deleteBuddy(id);

  @override
  bool get mergeable => true;

  /// The merged buddy's dives, cards, documents and photo tags move to the
  /// survivor, as the buddy merge moves them; the survivor keeps its own
  /// details.
  @override
  Future<DeleteReach> mergeReach(
    String id,
    String intoId, {
    Set<String> mergedBefore = const {},
  }) => linksMoved('buddies', id, intoId);

  @override
  Future<void> merge(String id, String intoId, String? ownerId) async {
    final survivor = await _r.buddies.getBuddyById(intoId);
    if (survivor == null) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Buddy $intoId no longer exists.',
        details: {'id': intoId},
      );
    }
    await _r.buddies.mergeBuddies(
      mergedBuddy: survivor,
      buddyIds: [intoId, id],
    );
  }
}
