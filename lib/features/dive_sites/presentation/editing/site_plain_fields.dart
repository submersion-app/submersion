import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The site page's header block: a card, though not a section (issue #4527).
const String siteHeaderCardId = 'header';

String _card(SiteDetailSectionId id) => id.name;

/// The site's name, edited on the header block.
final siteNameField = EditField<DiveSite, String>(
  id: 'name',
  cardId: siteHeaderCardId,
  read: (site) => site.name,
  write: (site, name) => site.copyWith(name: name),
);

/// The site's cover photo, a card of its own though drawn on the header
/// block (issue #2023): on a shared library site it is the reader's own,
/// kept on this device, never a field proposed to the owner.
const String siteCoverCardId = 'cover';

/// The photo chosen to stand for the site (issue #2023), held in its own
/// card and written on Save by the cover writer.
final siteCoverField = EditField<DiveSite, String?>(
  id: 'cover',
  cardId: siteCoverCardId,
  read: (site) => site.coverMediaId,
  write: (site, id) => id == null
      ? site.copyWith(clearCoverMediaId: true)
      : site.copyWith(coverMediaId: id),
);

/// The dive types the site adds to a dive it is assigned to (issue #2026),
/// edited on the Location card, which shows it (issue #5693). Null follows
/// the site's types.
final siteDiveTypeIdsField = EditField<DiveSite, List<String>?>(
  id: 'diveTypeIds',
  cardId: _card(SiteDetailSectionId.location),
  read: (site) => site.diveTypeIds,
  write: (site, ids) => ids == null
      ? site.copyWith(clearDiveTypeIds: true)
      : site.copyWith(diveTypeIds: ids),
  // By content: every pick builds a new list, and the same ids are no edit.
  equals: (a, b) => a == null ? b == null : b != null && listEquals(a, b),
);

/// The site's water, edited on the header block.
final siteWaterTypeField = EditField<DiveSite, WaterType?>(
  id: 'waterType',
  cardId: siteHeaderCardId,
  read: (site) => site.waterType,
  write: (site, water) => water == null
      ? site.copyWith(clearWaterType: true)
      : site.copyWith(waterType: water),
);

/// The site's position, edited on the Location card.
final siteLocationField = EditField<DiveSite, GeoPoint?>(
  id: 'location',
  cardId: _card(SiteDetailSectionId.location),
  read: (site) => site.location,
  write: (site, point) => point == null
      ? site.copyWith(clearLocation: true)
      : site.copyWith(location: point),
);

final siteCountryField = EditField<DiveSite, String?>(
  id: 'country',
  cardId: _card(SiteDetailSectionId.location),
  read: (site) => site.country,
  // Clearing the country clears its code too, as the entity does: a code
  // names its country.
  write: (site, country) => country == null
      ? site.copyWith(clearCountry: true)
      : site.copyWith(country: country),
);

final siteCountryCodeField = EditField<DiveSite, String?>(
  id: 'countryCode',
  cardId: _card(SiteDetailSectionId.location),
  read: (site) => site.countryCode,
  write: (site, code) => code == null
      ? site.copyWith(clearCountryCode: true)
      : site.copyWith(countryCode: code),
);

final siteRegionField = _text(
  'region',
  SiteDetailSectionId.location,
  read: (site) => site.region,
  set: (site, v) => site.copyWith(region: v),
  clear: (site) => site.copyWith(clearRegion: true),
);

final siteCityField = _text(
  'city',
  SiteDetailSectionId.location,
  read: (site) => site.city,
  set: (site, v) => site.copyWith(city: v),
  clear: (site) => site.copyWith(clearCity: true),
);

final siteIslandField = _text(
  'island',
  SiteDetailSectionId.location,
  read: (site) => site.island,
  set: (site, v) => site.copyWith(island: v),
  clear: (site) => site.copyWith(clearIsland: true),
);

final siteBodyOfWaterField = _text(
  'bodyOfWater',
  SiteDetailSectionId.location,
  read: (site) => site.bodyOfWater,
  set: (site, v) => site.copyWith(bodyOfWater: v),
  clear: (site) => site.copyWith(clearBodyOfWater: true),
);

/// The site's bearing to shore, in magnetic degrees, edited on the Access
/// card. 360 is north again, so it is kept as 0; any other value is kept
/// as typed, for [siteShoreBearingIsValid] to judge.
final siteShoreBearingField = EditField<DiveSite, double?>(
  id: 'shoreBearingDeg',
  cardId: _card(SiteDetailSectionId.access),
  read: (site) => site.shoreBearingDeg,
  write: (site, degrees) => degrees == null
      ? site.copyWith(clearShoreBearingDeg: true)
      : site.copyWith(shoreBearingDeg: degrees == 360 ? 0 : degrees),
);

/// Whether the sitting's bearing to shore can be saved: none, or a
/// bearing from 0 to 360, which is north twice. One stored off the compass
/// and unchanged is not the diver's to fix before saving another card.
bool siteShoreBearingIsValid(EditSession<DiveSite> session) {
  final bearing = session.valueOf(siteShoreBearingField);
  if (bearing == null || (bearing >= 0 && bearing <= 360)) return true;
  return bearing == session.stored.shoreBearingDeg;
}

/// The site's altitude, in metres, edited on the Altitude card.
final siteAltitudeField = EditField<DiveSite, double?>(
  id: 'altitude',
  cardId: _card(SiteDetailSectionId.altitude),
  read: (site) => site.altitude,
  write: (site, metres) => metres == null
      ? site.copyWith(clearAltitude: true)
      : site.copyWith(altitude: metres),
);

/// The site's shallowest point, in metres, edited on the Depth card.
final siteMinDepthField = EditField<DiveSite, double?>(
  id: 'minDepth',
  cardId: _card(SiteDetailSectionId.depth),
  read: (site) => site.minDepth,
  write: (site, metres) => metres == null
      ? site.copyWith(clearMinDepth: true)
      : site.copyWith(minDepth: metres),
);

/// The site's deepest point, in metres, edited on the Depth card.
final siteMaxDepthField = EditField<DiveSite, double?>(
  id: 'maxDepth',
  cardId: _card(SiteDetailSectionId.depth),
  read: (site) => site.maxDepth,
  write: (site, metres) => metres == null
      ? site.copyWith(clearMaxDepth: true)
      : site.copyWith(maxDepth: metres),
);

final siteDifficultyField = EditField<DiveSite, SiteDifficulty?>(
  id: 'difficulty',
  cardId: _card(SiteDetailSectionId.difficulty),
  read: (site) => site.difficulty,
  write: (site, level) => level == null
      ? site.copyWith(clearDifficulty: true)
      : site.copyWith(difficulty: level),
);

final siteRatingField = EditField<DiveSite, double?>(
  id: 'rating',
  cardId: _card(SiteDetailSectionId.rating),
  read: (site) => site.rating,
  write: (site, stars) => stars == null
      ? site.copyWith(clearRating: true)
      : site.copyWith(rating: stars),
);

final siteHazardsField = _text(
  'hazards',
  SiteDetailSectionId.hazards,
  read: (site) => site.hazards,
  set: (site, v) => site.copyWith(hazards: v),
  clear: (site) => site.copyWith(clearHazards: true),
);

final siteParkingInfoField = _text(
  'parkingInfo',
  SiteDetailSectionId.access,
  read: (site) => site.parkingInfo,
  set: (site, v) => site.copyWith(parkingInfo: v),
  clear: (site) => site.copyWith(clearParkingInfo: true),
);

final siteAccessNotesField = _text(
  'accessNotes',
  SiteDetailSectionId.access,
  read: (site) => site.accessNotes,
  set: (site, v) => site.copyWith(accessNotes: v),
  clear: (site) => site.copyWith(clearAccessNotes: true),
);

final siteMooringNumberField = _text(
  'mooringNumber',
  SiteDetailSectionId.access,
  read: (site) => site.mooringNumber,
  set: (site, v) => site.copyWith(mooringNumber: v),
  clear: (site) => site.copyWith(clearMooringNumber: true),
);

/// The site's street address, on the Contact card (issue #5073).
final siteAddressField = _text(
  'address',
  SiteDetailSectionId.contact,
  read: (site) => site.address,
  set: (site, v) => site.copyWith(address: v),
  clear: (site) => site.copyWith(clearAddress: true),
);

final sitePhoneField = _text(
  'phone',
  SiteDetailSectionId.contact,
  read: (site) => site.phone,
  set: (site, v) => site.copyWith(phone: v),
  clear: (site) => site.copyWith(clearPhone: true),
);

final siteEmailField = _text(
  'email',
  SiteDetailSectionId.contact,
  read: (site) => site.email,
  set: (site, v) => site.copyWith(email: v),
  clear: (site) => site.copyWith(clearEmail: true),
);

final siteWebsiteField = _text(
  'website',
  SiteDetailSectionId.contact,
  read: (site) => site.website,
  set: (site, v) => site.copyWith(website: v),
  clear: (site) => site.copyWith(clearWebsite: true),
);

/// The site's opening hours, on their own card; hours with nothing in them
/// are written as none.
final siteOpeningHoursField = EditField<DiveSite, OpeningHours?>(
  id: 'openingHours',
  cardId: _card(SiteDetailSectionId.openingHours),
  read: (site) => site.openingHours,
  write: (site, hours) => hours == null || hours.isEmpty
      ? site.copyWith(clearOpeningHours: true)
      : site.copyWith(openingHours: hours),
);

/// How divers get in at the site; the order carries no meaning.
final siteEntryMethodsField = EditField<DiveSite, List<EntryMethod>>(
  id: 'entryMethods',
  cardId: _card(SiteDetailSectionId.access),
  read: (site) => site.entryMethods,
  write: (site, methods) => site.copyWith(entryMethods: methods),
  equals: _sameMethods,
);

/// How divers get out at the site; the order carries no meaning.
final siteExitMethodsField = EditField<DiveSite, List<EntryMethod>>(
  id: 'exitMethods',
  cardId: _card(SiteDetailSectionId.access),
  read: (site) => site.exitMethods,
  write: (site, methods) => site.copyWith(exitMethods: methods),
  equals: _sameMethods,
);

bool _sameMethods(List<EntryMethod> a, List<EntryMethod> b) =>
    setEquals(a.toSet(), b.toSet());

/// Every field a site's sitting edits, in card order: what the field
/// census checks against the table's columns.
final List<EditField<DiveSite, Object?>> siteSittingFields = [
  siteNameField,
  siteCoverField,
  siteWaterTypeField,
  siteDiveTypeIdsField,
  siteDescriptionField,
  siteMinDepthField,
  siteMaxDepthField,
  siteDifficultyField,
  siteRatingField,
  siteHazardsField,
  siteParkingInfoField,
  siteAccessNotesField,
  siteMooringNumberField,
  siteShoreBearingField,
  siteEntryMethodsField,
  siteExitMethodsField,
  siteLocationField,
  siteAddressField,
  sitePhoneField,
  siteEmailField,
  siteWebsiteField,
  siteOpeningHoursField,
  siteCountryField,
  siteCountryCodeField,
  siteRegionField,
  siteCityField,
  siteIslandField,
  siteBodyOfWaterField,
  siteNotesField,
  siteAltitudeField,
];

/// A free-text value of [card]; null is no value.
EditField<DiveSite, String?> _text(
  String id,
  SiteDetailSectionId card, {
  required String? Function(DiveSite site) read,
  required DiveSite Function(DiveSite site, String value) set,
  required DiveSite Function(DiveSite site) clear,
}) => EditField<DiveSite, String?>(
  id: id,
  cardId: card.name,
  read: read,
  write: (site, value) => value == null ? clear(site) : set(site, value),
);
