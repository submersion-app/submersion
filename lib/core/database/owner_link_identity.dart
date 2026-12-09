import 'package:uuid/uuid.dart';

/// The id of the `media_owner_links` row linking [mediaId] to the record
/// [ownerId] of [kind] (issue #5272). [kind] is the owner kind's storage
/// name: `dive`, `site`, `trip`, `equipment` or `diveCenter`.
///
/// Deterministic, so the v430 fold and the inbound-sync fold mint the same
/// id on every device, and a tombstone written on one device matches the
/// link another device would make. The name string is frozen: changing it
/// would fork every link in a synced fleet.
String mediaOwnerLinkId(String mediaId, String kind, String ownerId) =>
    const Uuid().v5(
      Namespace.url.value,
      'submersion:media-owner:$mediaId:$kind:$ownerId',
    );

/// The id of the `document_owner_links` row linking [documentId] to the
/// record [ownerId] of [kind] (issue #5272): `dive`, `site`, `trip`,
/// `equipment`, `course`, `certification`, `buddy` or `diveCenter`. Frozen
/// like [mediaOwnerLinkId].
String documentOwnerLinkId(String documentId, String kind, String ownerId) =>
    const Uuid().v5(
      Namespace.url.value,
      'submersion:document-owner:$documentId:$kind:$ownerId',
    );
