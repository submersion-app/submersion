import 'package:uuid/uuid.dart';

/// The sync entity of `trip_site_wishes`.
const tripSiteWishEntity = 'tripSiteWishes';

/// The `settings` key of the wish ids this device dropped when it settled two
/// copies of a wish (`ReplacedWishIds`). Device-local: listed in
/// `deviceLocalSettingsKeys`.
const replacedWishIdsSettingsKey = 'sync_replaced_wish_ids';

/// The id of the `trip_site_wishes` row for [siteId] on [tripId].
///
/// Deterministic, so the same wish made on two devices is one row under sync
/// rather than two that have to be settled. Wishes stored before this id
/// existed keep the random one they have, so every removal logs this id next
/// to the row's own: it is the one name for the wish that every device can
/// work out, whatever id its copy has. The name string is frozen: changing it
/// would fork every wish in a synced fleet.
String tripSiteWishId(String tripId, String siteId) => const Uuid().v5(
  Namespace.url.value,
  'submersion:trip-site-wish:$tripId:$siteId',
);
