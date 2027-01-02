import 'package:flutter/foundation.dart' show setEquals;

import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// The location fields a lookup can fill, by the names a [SiteLookupNote]
/// stores them under.
enum SiteLocationField { country, region, city, bodyOfWater, waterType }

bool _isBlank(String? value) => value == null || value.trim().isEmpty;

/// The fields of [site] that are still empty.
Set<SiteLocationField> blankLocationFields(DiveSite site) => {
  if (_isBlank(site.country)) SiteLocationField.country,
  if (_isBlank(site.region)) SiteLocationField.region,
  if (_isBlank(site.city)) SiteLocationField.city,
  if (_isBlank(site.bodyOfWater)) SiteLocationField.bodyOfWater,
  if (site.waterType == null) SiteLocationField.waterType,
};

/// What one finished lookup left empty on a site, and where the site was
/// when it was asked (issue #4992).
///
/// OpenStreetMap has no answer for some fields at some places: no body of
/// water for a pool or a cenote, no town for a point offshore. Without a
/// note those sites were offered again on every run and came back
/// "unchanged" every time.
class SiteLookupNote {
  const SiteLookupNote({
    required this.latitude,
    required this.longitude,
    required this.blank,
    this.typeIds,
  });

  /// The note for [site] as it stands after the lookup that answered
  /// [found], or null when there is nothing to remember: no coordinates, or
  /// no field that is empty on the site because OpenStreetMap had nothing.
  ///
  /// A field counts only when it is empty on the site *and* in [found]. A
  /// field the lookup did answer but that was not written (a library site this
  /// profile may not edit, say) is not OpenStreetMap's gap, and a body of
  /// water or an address whose lookup failed was never really asked.
  ///
  /// [typeIds] are the site types the water type was judged with, or null
  /// when the run did not ask for it, which leaves it out.
  static SiteLookupNote? of(
    DiveSite site,
    PlaceLookup found, {
    required Set<String>? typeIds,
  }) {
    final point = site.location;
    if (point == null) return null;
    final blank = {
      for (final field in blankLocationFields(site))
        if (field != SiteLocationField.waterType || typeIds != null)
          if (_unanswered(field, found)) field,
    };
    if (blank.isEmpty) return null;
    return SiteLookupNote(
      latitude: point.latitude,
      longitude: point.longitude,
      blank: blank,
      typeIds: blank.contains(SiteLocationField.waterType) ? typeIds : null,
    );
  }

  static bool _unanswered(
    SiteLocationField field,
    PlaceLookup found,
  ) => switch (field) {
    SiteLocationField.country =>
      _isBlank(found.country) && !found.addressUnknown,
    SiteLocationField.region => _isBlank(found.region) && !found.addressUnknown,
    SiteLocationField.city => _isBlank(found.locality) && !found.addressUnknown,
    SiteLocationField.bodyOfWater =>
      _isBlank(found.bodyOfWater) && !found.bodyOfWaterUnknown,
    // Still empty although the water was asked: unknown there, not sure
    // enough to write unseen, or stopped by the site's types. Asking again
    // would end the same way until the types change.
    SiteLocationField.waterType => !found.bodyOfWaterUnknown,
  };

  final double latitude;
  final double longitude;

  /// The fields the lookup could not fill.
  final Set<SiteLocationField> blank;

  /// The site types an empty water type was judged with, as a pool or a
  /// cenote takes none from the sea around it (issue #6387). Null when the
  /// water type is not in [blank]: no other field depends on them.
  final Set<String>? typeIds;

  /// Whether asking again about [site], with [typeIds] as its site types
  /// now, would ask nothing new: it has not moved, and every field empty now
  /// was already empty after this lookup. A site moved, or a field cleared
  /// since, is asked about again, and so is one without a water type whose
  /// types have changed.
  bool covers(DiveSite site, {required Set<String> typeIds}) {
    final point = site.location;
    if (point == null) return false;
    final blankNow = blankLocationFields(site);
    return point.latitude == latitude &&
        point.longitude == longitude &&
        blank.containsAll(blankNow) &&
        (!blankNow.contains(SiteLocationField.waterType) ||
            setEquals(this.typeIds, typeIds));
  }

  @override
  bool operator ==(Object other) =>
      other is SiteLookupNote &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      setEquals(other.blank, blank) &&
      setEquals(other.typeIds, typeIds);

  @override
  int get hashCode => Object.hash(
    latitude,
    longitude,
    Object.hashAllUnordered(blank.map((f) => f.index)),
    Object.hashAllUnordered(typeIds ?? const {}),
  );
}

/// Where [SiteLookupNote]s are kept, keyed by site id.
///
/// Device-local: a note only spares this device a repeat question to
/// OpenStreetMap, so it is not logbook data and is not synced.
abstract interface class SiteLookupMemory {
  Future<Map<String, SiteLookupNote>> read();

  /// Replaces every stored note with [notes].
  Future<void> write(Map<String, SiteLookupNote> notes);
}
