import 'dart:convert';
import 'package:drift/drift.dart' show QueryRow, Variable;

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/agent_access/data/writes/json_object_codec.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';
import 'package:submersion/features/dive_sites/domain/services/site_contact_rules.dart';
import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart'
    show SharedItemKind;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/cover_writes.dart';
import 'package:submersion/features/agent_access/data/writes/families/item_share_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/merge_reach.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/site_country_code.dart';
import 'package:submersion/features/dive_sites/domain/site_dive_type_ids_codec.dart';
import 'package:submersion/features/documents/domain/entities/document.dart'
    show DocumentOwner, DocumentOwnerKind;

/// What a library reader may change: never in the library, kept per profile,
/// or on this device for the cover.
const _privateKeys = {'notes', 'rating', coverKey};

class SiteWrites extends WritableEntry {
  SiteWrites(this._r, {LibraryEditStamper? stamper})
    : _stamper = stamper ?? LibraryEditStamper();

  final RecordRepositories _r;
  final LibraryEditStamper _stamper;

  @override
  String get name => 'sites';

  @override
  String get table => 'dive_sites';

  @override
  late final Map<String, FieldCodec> fields = {
    'name': const FieldCodec.text(maxLength: 200),
    'description': const FieldCodec.text(allowBlank: true),
    'latitude': const FieldCodec.number(min: -90, max: 90, nullable: true),
    'longitude': const FieldCodec.number(min: -180, max: 180, nullable: true),
    'min_depth_m': const FieldCodec.number(min: 0, max: 350, nullable: true),
    'max_depth_m': const FieldCodec.number(min: 0, max: 350, nullable: true),
    'difficulty': FieldCodec.enumName(SiteDifficulty.values, nullable: true),
    'water_type': FieldCodec.enumName(WaterType.values, nullable: true),
    'country': const FieldCodec.text(maxLength: 200, nullable: true),
    'region': const FieldCodec.text(maxLength: 200, nullable: true),
    'city': const FieldCodec.text(maxLength: 200, nullable: true),
    'island': const FieldCodec.text(maxLength: 200, nullable: true),
    'body_of_water': const FieldCodec.text(maxLength: 200, nullable: true),
    'rating': const FieldCodec.number(min: 0, max: 5, nullable: true),
    'notes': const FieldCodec.text(allowBlank: true),
    'hazards': const FieldCodec.text(nullable: true),
    'access_notes': const FieldCodec.text(nullable: true),
    'mooring_number': const FieldCodec.text(maxLength: 200, nullable: true),
    'parking_info': const FieldCodec.text(nullable: true),
    // Contact details and opening hours (issue #5073).
    'street_address': const FieldCodec.text(
      maxLength: 500,
      nullable: true,
      trim: true,
    ),
    'phone': const FieldCodec.text(maxLength: 200, nullable: true, trim: true),
    'email': const _CheckedTextCodec(
      check: isValidSiteEmail,
      shape: 'an email address',
    ),
    'website': const _CheckedTextCodec(
      check: isValidSiteWebsite,
      shape: 'a web address (http or https)',
      // A booking page's address can run long; the app stores any length.
      maxLength: 2000,
    ),
    'opening_hours': const JsonObjectCodec(
      shape: 'an opening hours object',
      normalize: _openingHoursJson,
      nullable: true,
    ),
    // What a dive here takes from the site (issue #5778). An empty list of
    // exits means the same as the entry.
    'entry_methods': FieldCodec.enumSet(EntryMethod.values),
    'exit_methods': FieldCodec.enumSet(EntryMethod.values),
    // From sea level up, as the site editor takes it.
    'altitude_m': const FieldCodec.number(min: 0, max: 6000, nullable: true),
    // The dive types this site adds to a dive (issue #2026): null follows
    // the site's types, a list, even an empty one, replaces them.
    'dive_type_ids': const FieldCodec.referenceList(
      'dive_types',
      nullable: true,
    ),
    coverKey: coverCodec,
    'is_shared': const FieldCodec.flag(),
  };

  @override
  Set<String> get requiredOnCreate => const {'name'};

  @override
  final Map<String, RelationSpec> relations = const {
    'tags': RelationSpec(refEntity: 'tags'),
    'expected_species': RelationSpec(refEntity: 'species'),
    'types': RelationSpec(refEntity: 'site_types'),
    ...shareRelations,
  };

  @override
  String get note =>
      '$shareNote exit_methods [] means the same as the entry. '
      'dive_type_ids are the dive types a dive here gets: null follows the '
      'site\'s types, [] adds none. $coverKey takes '
      '${AgentCover.site.rule}, in an update';

  @override
  Set<String> get viewerReferences => const {coverKey, 'dive_type_ids'};

  /// A country written as it stands still re-reads a code the row lacks: an
  /// import may have stored the text alone, and the plan must not drop the
  /// write as unchanged.
  @override
  Set<String> get effectFields => const {'country'};

  @override
  Future<SideEffects> sideEffects(
    String id,
    String? ownerId,
    RecordUpdate update,
    Map<String, Object?> document,
  ) async {
    if (!update.values.containsKey('country')) return const SideEffects();
    final stored = document['country_code'] as String?;
    final code = countryCodeOnSave(
      country: update.values['country'] as String?,
      known: (country: document['country'] as String?, code: stored),
    );
    return code == stored
        ? const SideEffects()
        : SideEffects(fields: {'country_code': code});
  }

  /// The link table and column of each relation.
  static const _links = {
    'tags': ('site_tags', 'tag_id'),
    'expected_species': ('site_species', 'species_id'),
    'types': ('site_site_types', 'site_type_id'),
  };

  @override
  Future<Set<String>> currentRelation(String id, String relation) async {
    if (shareRelations.containsKey(relation)) {
      return shareRelation(_r, SharedItemKind.site, id, relation);
    }
    final (table, column) = _links[relation]!;
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT $column AS linked FROM $table WHERE site_id = ?',
          variables: [Variable.withString(id)],
        )
        .get();
    return {for (final row in rows) row.read<String>('linked')};
  }

  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async {
    final media = await _r.media.partitionMediaForSiteDeletion([id]);
    final documents = await countDocuments(await deletedDocumentOwners(id));
    // A photo of a dive the set also deletes is that dive's to count.
    final dives = [...?alongside['dives']];
    final divesOwn = dives.isEmpty
        ? 0
        : await countRows(
            'media',
            'EXISTS (SELECT 1 FROM media_owner_links l WHERE l.media_id = '
                'media.id AND l.site_id = ?1) AND EXISTS (SELECT 1 FROM '
                'media_owner_links l WHERE l.media_id = media.id AND '
                'l.dive_id IN (${marksFrom2(dives.length)}))',
            id,
            dives,
          );
    final kept = media.unlinkIds.length - divesOwn;
    return DeleteReach(
      // A dive the set deletes goes, rather than losing its site.
      linkedDives: await countDivesByOwner(
        'SELECT diver_id AS owner, COUNT(*) AS n FROM dives WHERE site_id = ?1 '
        'AND id NOT IN (${marksFrom2(dives.length)}) GROUP BY diver_id',
        id,
        dives,
      ),
      records: {
        if (documents > 0) 'documents': documents,
        if (media.doomed.isNotEmpty) 'media': media.doomed.length,
      },
      parts: await countCascaded('dive_sites', id),
      unlinked: {
        ...await countUnlinked(
          'dive_sites',
          id,
          except: const {'dives', 'documents', 'media'},
        ),
        if (kept > 0) 'media': kept,
      },
    );
  }

  @override
  Future<List<DocumentOwner>> deletedDocumentOwners(String id) async => [
    DocumentOwner(DocumentOwnerKind.site, id),
  ];

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    final problem =
        _pointBlock(check) ??
        await _siteTagBlock(check) ??
        await _unseenTypeBlock(check) ??
        await coverProblem(_r, AgentCover.site, check);
    if (problem != null) return problem;
    if (check.kind == ChangeKind.create) return null;
    final library = check.document?['shared_library_id'] != null;
    if (check.kind == ChangeKind.update) {
      // A library site is shared by its library, not one by one.
      if (library && check.values.containsKey('is_shared')) {
        return const PlanBlock(
          BlockReason.notPermitted,
          'is_shared: a shared site library site follows its library.',
        );
      }
      final share = await shareProblem(
        _r,
        SharedItemKind.site,
        check,
        // The op's own flag first, as a trip's share rule reads it.
        everyone:
            (check.values['is_shared'] ?? check.document?['is_shared']) == true,
        library: library,
      );
      if (share != null) return share;
    }
    if (!library) return null;
    // A local delete would drop the row for every profile here and leave the
    // library holding it. The app removes these through the library itself.
    if (check.kind == ChangeKind.delete) {
      return const PlanBlock(
        BlockReason.notPermitted,
        'This site belongs to a shared library. Remove it from the library '
        'in the app.',
      );
    }
    final mayEdit = await _stamper.mayEdit(
      check.id!,
      actingDiverId: check.ownerId,
    );
    if (mayEdit) return null;
    // updateSite would quietly keep the library's values and report success,
    // and the link writes would quietly skip, so the refusal has to happen
    // here.
    if (check.kind == ChangeKind.update &&
        check.relations.values.every((delta) => delta.isEmpty) &&
        check.values.keys.every(
          (key) =>
              _privateKeys.contains(key) ||
              // A country restated as it stands is no edit of the library's.
              (key == 'country' &&
                  check.values[key] == check.document?['country']),
        )) {
      return null;
    }
    return const PlanBlock(
      BlockReason.notPermitted,
      'This profile may only change its own notes, rating and cover photo '
      'on this shared library site.',
    );
  }

  /// A block for a tag the site editor would not offer: one not used for
  /// sites.
  Future<PlanBlock?> _siteTagBlock(WriteCheck check) async {
    final added = check.relations['tags']?.add ?? const <String>{};
    if (added.isEmpty) return null;
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT id, applies_to_sites FROM tags WHERE id IN '
          '(${List.filled(added.length, '?').join(', ')})',
          variables: [for (final id in added) Variable.withString(id)],
        )
        .get();
    // A change earlier in the set to a tag's scopes is what the link meets.
    bool forSites(QueryRow row) => switch (check.soFar.values[(
      'tags',
      row.read<String>('id'),
    )]?['scopes']) {
      final String scopes => scopes.split(',').contains('sites'),
      _ => row.read<bool>('applies_to_sites'),
    };
    final other = [
      for (final row in rows)
        if (!forSites(row)) row.read<String>('id'),
    ];
    if (other.isEmpty) return null;
    return PlanBlock(
      BlockReason.invalidValue,
      'tags: ${other.join(', ')} is not used for sites. Add sites to its '
      'scopes first.',
    );
  }

  /// A block for a list of dive types that drops one this profile cannot
  /// see: another profile's, or another library member's, which may be on no
  /// row here. Only its owner can drop it, so the site editor keeps it too.
  /// Null, following the site's types, still clears the list.
  Future<PlanBlock?> _unseenTypeBlock(WriteCheck check) async {
    final wanted = decodeSiteDiveTypeIds(
      check.values['dive_type_ids'] as String?,
    );
    final stored = check.document?['dive_type_ids'];
    if (wanted == null || stored is! List) return null;
    final dropped = stored.cast<String>().toSet().difference(wanted.toSet());
    if (dropped.isEmpty) return null;
    // The owner's own, and those of the profile active in the app, which
    // edits a site shared with it and a library site, which has no owner.
    final seen = {
      for (final diverId in {check.ownerId, await _r.activeDiverId?.call()})
        for (final type in await _r.diveTypes.getAllDiveTypes(diverId: diverId))
          type.id,
    };
    final library = check.document?['shared_library_id'] != null;
    final kept = [
      for (final id in dropped.difference(seen))
        // Outside a library, an id nothing has is a deleted type's.
        if (library || await _r.diveTypes.getDiveTypeById(id) != null) id,
    ];
    if (kept.isEmpty) return null;
    return PlanBlock(
      BlockReason.notPermitted,
      'dive_type_ids: ${kept.join(', ')} is a dive type this profile cannot '
      'see, so only its owner can drop it. Keep it in the list, or send null '
      'to follow the site\'s types.',
    );
  }

  /// A site has a position or none, never half of one.
  PlanBlock? _pointBlock(WriteCheck check) {
    final values = check.values;
    if (!values.containsKey('latitude') && !values.containsKey('longitude')) {
      return null;
    }
    Object? pick(String key) =>
        values.containsKey(key) ? values[key] : check.document?[key];
    if ((pick('latitude') == null) == (pick('longitude') == null)) return null;
    return const PlanBlock(
      BlockReason.invalidValue,
      'latitude and longitude are set or cleared together.',
    );
  }

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final blank = DiveSite(
      id: '',
      diverId: diverId,
      name: values['name']! as String,
    );
    final site = await _r.sites.createSite(_applied(blank, values));
    return site.id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final values = withoutCover(update.values);
    if (values.isNotEmpty) {
      final site = await _r.sites.getSiteById(id);
      if (site == null) {
        throw AgentToolException(
          AgentToolErrorCode.writeRefused,
          'Site $id no longer exists.',
          details: {'id': id},
        );
      }
      await _r.sites.updateSite(_applied(site, values), actingDiverId: ownerId);
    }
    // Tags as the site editor saves them, the whole list at once.
    if (update.relations['tags'] case final tags? when !tags.isEmpty) {
      final now = await currentRelation(id, 'tags');
      await _r.siteClassification.replaceTags(id, [
        ...now.difference(tags.remove),
        ...tags.add,
      ], actingDiverId: ownerId);
    }
    if (update.relations['types'] case final types? when !types.isEmpty) {
      final now = await currentRelation(id, 'types');
      await _r.siteClassification.replaceTypes(id, [
        ...now.difference(types.remove),
        ...types.add,
      ], actingDiverId: ownerId);
    }
    final site = await _r.sites.getSiteById(id);
    await applyShares(
      _r,
      SharedItemKind.site,
      id,
      ownerId,
      update,
      everyone: site?.isShared ?? false,
    );
    if (update.relations['expected_species'] case final species?) {
      for (final speciesId in species.add) {
        await _r.species.addExpectedSpecies(
          siteId: id,
          speciesId: speciesId,
          actingDiverId: ownerId,
        );
      }
      for (final speciesId in species.remove) {
        await _r.species.removeExpectedSpecies(
          id,
          speciesId,
          actingDiverId: ownerId,
        );
      }
    }
    await writeCover(_r, AgentCover.site, id, update.values);
  }

  @override
  bool get mergeable => true;

  /// A site merges into a site shared with its owner, which keeps its own
  /// owner and sharing, as the site merge keeps them.
  @override
  bool get mergesAcrossProfiles => true;

  @override
  Future<PlanBlock?> refuseMerge(
    String id,
    String intoId,
    String? ownerId,
  ) async {
    if (ownerId == null ||
        await _r.itemShares.isVisibleTo(SharedItemKind.site, intoId, ownerId)) {
      return null;
    }
    return PlanBlock(
      BlockReason.otherProfileReference,
      'merge_into: $intoId belongs to another profile and is not shared with '
      'this one.',
    );
  }

  /// The merged site's dives, photos, features, links and documents move to
  /// the survivor, which keeps its own details.
  @override
  Future<DeleteReach> mergeReach(
    String id,
    String intoId, {
    Set<String> mergedBefore = const {},
  }) => linksMoved('dive_sites', id, intoId);

  @override
  Future<void> merge(String id, String intoId, String? ownerId) async {
    final survivor = await _r.sites.getSiteById(intoId);
    final snapshot = survivor == null
        ? null
        : await _r.sites.mergeSites(
            mergedSite: survivor,
            siteIds: [intoId, id],
            actingDiverId: ownerId,
          );
    if (snapshot == null) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Site $id could not be merged into $intoId.',
        details: {'id': id, 'merge_into': intoId},
      );
    }
  }

  @override
  Future<void> delete(String id, String? ownerId) async {
    final deleted = await _r.sites.deleteSite(
      id,
      // A revert restores the rows, and its media needs the blobs still there.
      holdRemoteMedia: true,
      actingDiverId: ownerId,
    );
    if (deleted) return;
    throw AgentToolException(
      AgentToolErrorCode.writeRefused,
      'Another profile owns site $id, so it cannot be deleted from here.',
      details: {'id': id},
    );
  }

  DiveSite _applied(DiveSite site, Map<String, Object?> v) {
    bool clears(String key) => v.containsKey(key) && v[key] == null;
    T? value<T>(String key) => v[key] as T?;
    SiteDifficulty? difficulty() => v['difficulty'] == null
        ? null
        : SiteDifficulty.values.byName(v['difficulty']! as String);
    WaterType? water() => v['water_type'] == null
        ? null
        : WaterType.values.byName(v['water_type']! as String);
    final latitude = value<double>('latitude') ?? site.location?.latitude;
    final longitude = value<double>('longitude') ?? site.location?.longitude;
    // A country written here re-reads its code as the site editor does, so
    // the flag never stays on the country it replaced (issue #4426).
    final countryCode = v.containsKey('country')
        ? countryCodeOnSave(
            country: value<String>('country'),
            known: (country: site.country, code: site.countryCode),
          )
        : site.countryCode;
    return site.copyWith(
      name: value<String>('name'),
      isShared: value<bool>('is_shared'),
      description: value<String>('description'),
      location: latitude != null && longitude != null
          ? GeoPoint(latitude, longitude)
          : null,
      clearLocation: clears('latitude') || clears('longitude'),
      minDepth: value<double>('min_depth_m'),
      clearMinDepth: clears('min_depth_m'),
      maxDepth: value<double>('max_depth_m'),
      clearMaxDepth: clears('max_depth_m'),
      difficulty: difficulty(),
      clearDifficulty: clears('difficulty'),
      waterType: water(),
      clearWaterType: clears('water_type'),
      country: value<String>('country'),
      clearCountry: clears('country'),
      countryCode: countryCode,
      clearCountryCode: countryCode == null,
      region: value<String>('region'),
      clearRegion: clears('region'),
      city: value<String>('city'),
      clearCity: clears('city'),
      island: value<String>('island'),
      clearIsland: clears('island'),
      bodyOfWater: value<String>('body_of_water'),
      clearBodyOfWater: clears('body_of_water'),
      rating: value<double>('rating'),
      clearRating: clears('rating'),
      notes: value<String>('notes'),
      hazards: value<String>('hazards'),
      clearHazards: clears('hazards'),
      accessNotes: value<String>('access_notes'),
      clearAccessNotes: clears('access_notes'),
      mooringNumber: value<String>('mooring_number'),
      clearMooringNumber: clears('mooring_number'),
      parkingInfo: value<String>('parking_info'),
      clearParkingInfo: clears('parking_info'),
      address: value<String>('street_address'),
      clearAddress: clears('street_address'),
      phone: value<String>('phone'),
      clearPhone: clears('phone'),
      email: value<String>('email'),
      clearEmail: clears('email'),
      website: value<String>('website'),
      clearWebsite: clears('website'),
      entryMethods: _methodsOf(v['entry_methods']),
      exitMethods: _methodsOf(v['exit_methods']),
      diveTypeIds: switch (v['dive_type_ids']) {
        final String json => decodeSiteDiveTypeIds(json),
        final List<Object?> ids => ids.cast<String>(),
        _ => null,
      },
      clearDiveTypeIds: clears('dive_type_ids'),
      altitude: value<double>('altitude_m'),
      clearAltitude: clears('altitude_m'),
      openingHours: _openingHoursOf(v['opening_hours']),
      clearOpeningHours: clears('opening_hours'),
    );
  }
}

/// An agent's opening hours object, validated and written back in the
/// stored form. Refused when any part cannot be read (rather than saved
/// without it, which would change what the site says unseen), when it is
/// not this version (a newer one is stored as sent), or when it holds
/// nothing, since null is how hours are cleared.
Map<String, Object?> _openingHoursJson(Map<String, Object?> raw) {
  final version = raw['v'];
  if (version != null && version != 1) {
    throw FieldRefusal(
      'Opening hours are written as version 1; this is version $version.',
    );
  }
  final dropped = <String>[];
  final hours = decodeOpeningHours(jsonEncode(raw), onDrop: dropped.add);
  if (dropped.isNotEmpty) {
    throw FieldRefusal(
      'These opening hours have parts that cannot be read: '
      '${dropped.join('; ')}.',
    );
  }
  final encoded = encodeOpeningHours(hours);
  if (encoded == null) {
    throw const FieldRefusal(
      'These opening hours hold nothing readable; send null to clear them.',
    );
  }
  return (jsonDecode(encoded) as Map).cast<String, Object?>();
}

/// Entry or exit methods as sent (a list) or as parsed (names joined with
/// commas); null when the change leaves them alone.
List<EntryMethod>? _methodsOf(Object? raw) => switch (raw) {
  final String joined => decodeEntryMethods(joined),
  final List<Object?> names => decodeEntryMethods(names.join(',')),
  _ => null,
};

/// Opening hours as sent (an object) or as parsed (its JSON text).
OpeningHours? _openingHoursOf(Object? raw) => switch (raw) {
  final String json => decodeOpeningHours(json),
  final Map<Object?, Object?> map => decodeOpeningHours(jsonEncode(map)),
  _ => null,
};

/// Text that must pass [check] to be written: a site's email or website,
/// which the site page hands to another app.
class _CheckedTextCodec extends FieldCodec {
  const _CheckedTextCodec({
    required this.check,
    required this.shape,
    this.maxLength = 200,
  }) : super(nullable: true);

  final bool Function(String text) check;
  final String shape;
  final int maxLength;

  @override
  String get describe => shape;

  @override
  Object? parse(Object? raw) =>
      raw is String && raw.trim().isEmpty ? null : super.parse(raw);

  @override
  Object parseValue(Object raw) {
    final text =
        FieldCodec.text(
              maxLength: maxLength,
              nullable: true,
              trim: true,
            ).parseValue(raw)
            as String;
    if (!check(text)) throw FieldRefusal('This field takes $shape.');
    return text;
  }
}
