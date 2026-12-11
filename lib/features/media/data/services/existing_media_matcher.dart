import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// Finds a photo or video the diver already has, so an import of the same
/// picture onto another record links it instead of copying it (issue
/// #5272). A connector photo held in a sitting that a scan attached in the
/// meantime is found the same way, so the sitting's Save does not write it
/// twice.
///
/// A row is the diver's when any record it is attached to is theirs. Of
/// several copies (made before one item could be on many records) the
/// oldest is the one every device picks. A signature or a check-in photo
/// belongs to its one record and never matches.
class ExistingMediaMatcher {
  ExistingMediaMatcher(this._db);

  final AppDatabase _db;

  /// The records of each kind a diver owns, by the link column naming it.
  static const _owned = {
    'dive_id': 'dives',
    'site_id': 'dive_sites',
    'trip_id': 'trips',
    'equipment_id': 'equipment',
    'dive_center_id': 'dive_centers',
  };

  /// The id of the oldest live row of [diverId]'s with any of the given
  /// identities, or null. With no identity there is nothing to match. A
  /// record with no diver (a shared or older site, say) is every diver's,
  /// and a null [diverId] matches rows on such records only.
  Future<String?> match({
    String? platformAssetId,
    String? cloudAssetId,
    String? localPath,
    String? bookmarkRef,
    String? url,
    String? connectorAccountId,
    String? remoteAssetId,
    required String? diverId,
  }) async {
    // Each identity is a condition on the row and the values it binds.
    final identities = <(String, List<Variable<String>>)>[
      if (_given(platformAssetId) case final v?)
        _column('platform_asset_id', v),
      if (_given(cloudAssetId) case final v?) _column('cloud_asset_id', v),
      if (_given(localPath) case final v?) _column('local_path', v),
      if (_given(bookmarkRef) case final v?) _column('bookmark_ref', v),
      if (_given(url) case final v?) _column('url', v),
      // A connector asset is one per account: a Lightroom and an Immich
      // asset never share a row, even under one id.
      if ((_given(connectorAccountId), _given(remoteAssetId)) case (
        final account?,
        final asset?,
      ))
        (
          '(m.connector_account_id = ? AND m.remote_asset_id = ?)',
          [Variable.withString(account), Variable.withString(asset)],
        ),
    ];
    if (identities.isEmpty) return null;
    final same = identities.map((i) => i.$1).join(' OR ');
    final theirs = _owned.entries
        .map(
          (e) =>
              'l.${e.key} IN (SELECT id FROM ${e.value} '
              'WHERE diver_id IS NULL OR diver_id = ?)',
        )
        .join(' OR ');
    final row = await _db
        .customSelect(
          'SELECT m.id FROM media m '
          'WHERE ($same) '
          "AND m.file_type != 'instructor_signature' "
          'AND m.observation_id IS NULL '
          'AND EXISTS (SELECT 1 FROM media_owner_links l '
          'WHERE l.media_id = m.id AND ($theirs)) '
          'ORDER BY m.created_at, m.id LIMIT 1',
          variables: [
            for (final i in identities) ...i.$2,
            for (var k = 0; k < _owned.length; k++) Variable<String>(diverId),
          ],
        )
        .getSingleOrNull();
    return row?.read<String>('id');
  }

  static (String, List<Variable<String>>) _column(String name, String v) =>
      ('m.$name = ?', [Variable.withString(v)]);

  static String? _given(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}

/// Links a photo being imported to the copy the diver already has, if
/// any (issue #5272).
typedef LinkExistingMedia = Future<String?> Function(MediaItem item);

/// [LinkExistingMedia] over the database: the import's [MediaItem] names
/// the records it is for and the picture's identity; a match is attached to
/// those records instead of a new row being written.
class ExistingMediaLinker {
  ExistingMediaLinker(this._db)
    : _matcher = ExistingMediaMatcher(_db),
      _links = MediaOwnerLinkRepository();

  final AppDatabase _db;
  final ExistingMediaMatcher _matcher;
  final MediaOwnerLinkRepository _links;

  /// The id of the row [item] was linked to, or null when the caller is to
  /// write [item] as a new row: no match, no record to attach it to, or a
  /// signature or check-in photo, which are never shared.
  Future<String?> linkExisting(MediaItem item) async {
    if (item.isSignature || item.observationId != null) return null;
    final owners = item.owners.refs;
    if (owners.isEmpty) return null;
    final id = await _matcher.match(
      platformAssetId: item.platformAssetId,
      cloudAssetId: item.cloudAssetId,
      localPath: item.localPath,
      bookmarkRef: item.bookmarkRef,
      url: item.url,
      connectorAccountId: item.connectorAccountId,
      remoteAssetId: item.remoteAssetId,
      diverId: await _diverOf(owners.first),
    );
    if (id == null) return null;
    for (final owner in owners) {
      await _links.link(id, owner);
    }
    return id;
  }

  Future<String?> _diverOf(MediaOwnerRef owner) async {
    final table = ExistingMediaMatcher._owned[owner.kind.column];
    if (table == null) return null;
    final row = await _db
        .customSelect(
          'SELECT diver_id FROM $table WHERE id = ?',
          variables: [Variable.withString(owner.id)],
        )
        .getSingleOrNull();
    return row?.readNullable<String>('diver_id');
  }
}
