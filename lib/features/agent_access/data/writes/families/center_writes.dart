import 'dart:convert';

import 'package:drift/drift.dart' show QueryRow, Variable;

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/opening_hours_field.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/media/data/repositories/dive_center_media_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/documents/domain/entities/document.dart'
    show DocumentOwner, DocumentOwnerKind;

/// Dive centers, through the repository the center pages use. A center has a
/// position or none, and fill hours or none; deleting one takes it off its
/// dives, fills and places and takes its documents and gear notes.
class CenterWrites extends WritableEntry {
  CenterWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'centers';

  @override
  String get table => 'dive_centers';

  @override
  late final Map<String, FieldCodec> fields = {
    'name': const FieldCodec.text(maxLength: 200),
    for (final key in const [
      'street',
      'city',
      'state_province',
      'postal_code',
      'country',
      'phone',
      'whatsapp',
      'email',
      'website',
    ])
      key: const FieldCodec.text(maxLength: 200, nullable: true),
    'affiliations': const FieldCodec.textList(
      maxItems: 20,
      maxLength: 60,
      separator: ',',
    ),
    'latitude': const FieldCodec.number(min: -90, max: 90, nullable: true),
    'longitude': const FieldCodec.number(min: -180, max: 180, nullable: true),
    'rating': const FieldCodec.number(min: 0, max: 5, nullable: true),
    'notes': const FieldCodec.text(allowBlank: true),
    'fill_opens_at_min': const FieldCodec.integer(
      min: 0,
      max: 1439,
      nullable: true,
    ),
    'fill_closes_at_min': const FieldCodec.integer(
      min: 0,
      max: 1439,
      nullable: true,
    ),
    'opening_hours': openingHoursField,
    'is_permanently_closed': const FieldCodec.flag(),
    // When the diver last checked the price list (issue #5286).
    'prices_as_of': const FieldCodec.calendarDate(nullable: true),
  };

  /// The centre's tags (issue #5286), as the centre page saves them.
  @override
  final Map<String, RelationSpec> relations = const {
    'tags': RelationSpec(refEntity: 'tags'),
  };

  @override
  Future<Set<String>> currentRelation(String id, String relation) async => {
    for (final t in await _r.centerTags.getTagsFor(id)) t.id,
  };

  @override
  Set<String> get requiredOnCreate => const {'name'};

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async =>
      _pairBlock(check, 'latitude', 'longitude') ??
      _pairBlock(check, 'fill_opens_at_min', 'fill_closes_at_min') ??
      await _centerTagBlock(check);

  /// A block for a tag the centre page would not offer: one not used for
  /// dive centres, as the site writes refuse a tag not used for sites.
  Future<PlanBlock?> _centerTagBlock(WriteCheck check) async {
    final added = check.relations['tags']?.add ?? const <String>{};
    if (added.isEmpty) return null;
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT id, applies_to_centers FROM tags WHERE id IN '
          '(${List.filled(added.length, '?').join(', ')})',
          variables: [for (final id in added) Variable.withString(id)],
        )
        .get();
    // A change earlier in the set to a tag's scopes is what the link meets.
    bool forCenters(QueryRow row) => switch (check.soFar.values[(
      'tags',
      row.read<String>('id'),
    )]?['scopes']) {
      final String scopes => scopes.split(',').contains('centers'),
      _ => row.read<bool>('applies_to_centers'),
    };
    final other = [
      for (final row in rows)
        if (!forCenters(row)) row.read<String>('id'),
    ];
    if (other.isEmpty) return null;
    return PlanBlock(
      BlockReason.invalidValue,
      'tags: ${other.join(', ')} is not used for dive centers. Add centers '
      'to its scopes first.',
    );
  }

  /// A block when the change leaves one of [a] and [b] set without the
  /// other, as the center editor never stores.
  PlanBlock? _pairBlock(WriteCheck check, String a, String b) {
    final values = check.values;
    if (!values.containsKey(a) && !values.containsKey(b)) return null;
    Object? pick(String key) =>
        values.containsKey(key) ? values[key] : check.document?[key];
    if ((pick(a) == null) == (pick(b) == null)) return null;
    return PlanBlock(
      BlockReason.invalidValue,
      '$a and $b are set or cleared together.',
    );
  }

  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async {
    final documents = await countDocuments(await deletedDocumentOwners(id));
    // A photo only of the center goes; one a dive, site or gear item also
    // holds stays, without the center (issue #1744).
    final media = await DiveCenterMediaRepository()
        .partitionMediaForDiveCenterDeletion([id]);
    // A dive the set deletes goes, rather than losing its center.
    final dives = [...?alongside['dives']];
    return DeleteReach(
      linkedDives: await countDivesByOwner(
        'SELECT diver_id AS owner, COUNT(*) AS n FROM dives '
        'WHERE dive_center_id = ?1 AND id NOT IN (${marksFrom2(dives.length)}) '
        'GROUP BY diver_id',
        id,
        dives,
      ),
      records: {
        if (documents > 0) 'documents': documents,
        if (media.doomed.isNotEmpty) 'media': media.doomed.length,
      },
      parts: await countCascaded('dive_centers', id),
      unlinked: {
        ...await countUnlinked(
          'dive_centers',
          id,
          except: const {'dives', 'documents', 'media'},
        ),
        if (media.unlinkIds.isNotEmpty) 'media': media.unlinkIds.length,
      },
    );
  }

  @override
  Future<List<DocumentOwner>> deletedDocumentOwners(String id) async => [
    DocumentOwner(DocumentOwnerKind.diveCenter, id),
  ];

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now();
    final blank = DiveCenter(
      id: '',
      diverId: diverId,
      name: values['name']! as String,
      createdAt: now,
      updatedAt: now,
    );
    return (await _r.centers.createDiveCenter(_applied(blank, values))).id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final current = await _r.centers.getDiveCenterById(id);
    if (current == null) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Dive center $id no longer exists.',
        details: {'id': id},
      );
    }
    if (update.values.isNotEmpty) {
      await _r.centers.updateDiveCenter(_applied(current, update.values));
    }
    // Tags as the centre page saves them, the whole list at once.
    if (update.relations['tags'] case final tags? when !tags.isEmpty) {
      final now = await currentRelation(id, 'tags');
      await _r.centerTags.replaceTags(id, [
        ...now.difference(tags.remove),
        ...tags.add,
      ]);
    }
  }

  /// A revert restores the center and its photos, and the photos need their
  /// uploaded copies still there (issue #1744).
  @override
  Future<void> delete(String id, String? ownerId) =>
      _r.centers.deleteDiveCenter(id, holdRemoteMedia: true);

  /// [center] with the named values, a key sent as null cleared.
  DiveCenter _applied(DiveCenter center, Map<String, Object?> v) {
    T? kept<T>(String key, T? now) => v.containsKey(key) ? v[key] as T? : now;
    final affiliations = v['affiliations'];
    return DiveCenter(
      id: center.id,
      diverId: center.diverId,
      name: v['name'] as String? ?? center.name,
      street: kept('street', center.street),
      city: kept('city', center.city),
      stateProvince: kept('state_province', center.stateProvince),
      postalCode: kept('postal_code', center.postalCode),
      latitude: kept('latitude', center.latitude),
      longitude: kept('longitude', center.longitude),
      country: kept('country', center.country),
      phone: kept('phone', center.phone),
      whatsapp: kept('whatsapp', center.whatsapp),
      email: kept('email', center.email),
      website: kept('website', center.website),
      affiliations: affiliations is String
          ? [for (final a in jsonDecode(affiliations) as List) '$a']
          : center.affiliations,
      // Agents read the numbers but do not set them (issue #5661).
      affiliationNumbers: center.affiliationNumbers,
      rating: kept('rating', center.rating),
      notes: v['notes'] as String? ?? center.notes,
      fillOpensAt: kept('fill_opens_at_min', center.fillOpensAt),
      fillClosesAt: kept('fill_closes_at_min', center.fillClosesAt),
      openingHours: v.containsKey('opening_hours')
          ? openingHoursFromWrite(v['opening_hours'])
          : center.openingHours,
      isPermanentlyClosed:
          v['is_permanently_closed'] as bool? ?? center.isPermanentlyClosed,
      // Agents cannot set a logo; an edit keeps the one the diver picked.
      logo: center.logo,
      // Nor a stamp; an edit keeps the one the diver made.
      stampSvg: center.stampSvg,
      // The codec hands the day over as YYYY-MM-DD, not as a DateTime.
      pricesAsOf: v.containsKey('prices_as_of')
          ? utcCalendarDay(v['prices_as_of'])
          : center.pricesAsOf,
      createdAt: center.createdAt,
      updatedAt: center.updatedAt,
    );
  }
}
