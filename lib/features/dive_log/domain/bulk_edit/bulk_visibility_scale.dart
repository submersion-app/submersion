import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// A dive's own water type and its site's, as stored (issue #5212). The
/// dive is labelled by its own, else its site's, as
/// `Dive.effectiveWaterType` reads it; both halves are kept so bulk edit can
/// work out what a site or water type change in the same edit leaves.
typedef DiveWaterTypes = ({WaterType? own, WaterType? site});

/// The water type [dive] reads once a bulk edit is written (issue #5212).
///
/// Mirrors the order `BulkDiveEditService.apply` writes in: the site first,
/// whose snap empties the dive's own water type when the new site has one
/// (`waterTypeAfterSiteAssign`), then the Water type row on top. A cleared
/// Water type row ([setsWaterType] with a null [waterType]) leaves the site's.
WaterType? waterTypeAfterBulkEdit(
  DiveWaterTypes dive, {
  bool setsSite = false,
  DiveSite? site,
  bool setsWaterType = false,
  WaterType? waterType,
}) {
  var own = dive.own;
  var siteWater = dive.site;
  if (setsSite) {
    if (site?.waterType != null) own = null;
    siteWater = site?.waterType;
  }
  if (setsWaterType) own = waterType;
  return own ?? siteWater;
}

/// The one scale every dive of [selection] reads on after the edit, or null
/// when they read on different scales, so a band picked there stands for
/// different metres on different dives. An empty selection reads on salt.
///
/// [tripScales] lines up with [selection]: each dive's trip scale (issue
/// #5543), null for a dive whose trip lends none. A trip scale replaces the
/// water type's. A Trip row in the edit ([setsTrip]) gives every dive
/// [newTripScale], null when the new trip lends none or the trip is cleared.
///
/// A null [selection], its water types and trips not read yet (or the read
/// failed), claims no scale unless the edit sets the trip on every dive: a
/// range shown before then could differ from the one the save writes.
VisibilityScale? bulkVisibilityScale(
  VisibilityScales scales,
  Iterable<DiveWaterTypes>? selection, {
  Iterable<VisibilityScale?>? tripScales,
  bool setsSite = false,
  DiveSite? site,
  bool setsWaterType = false,
  WaterType? waterType,
  bool setsTrip = false,
  VisibilityScale? newTripScale,
}) {
  if (selection == null) {
    // The dives' trips are read with their water types, so only an edit
    // that sets the trip on every dive settles the scale: the new trip's,
    // else the water type the edit also sets.
    if (!setsTrip) return null;
    if (newTripScale != null) return newTripScale;
    return setsWaterType && waterType != null
        ? scales.forWaterType(waterType)
        : null;
  }
  final trips = tripScales?.toList() ?? const <VisibilityScale?>[];
  final distinct = {
    for (final (i, dive) in selection.indexed)
      effectiveVisibilityScale(
        diverScales: scales,
        waterType: waterTypeAfterBulkEdit(
          dive,
          setsSite: setsSite,
          site: site,
          setsWaterType: setsWaterType,
          waterType: waterType,
        ),
        tripScale: setsTrip
            ? newTripScale
            : (i < trips.length ? trips[i] : null),
      ),
  };
  if (distinct.isEmpty) return scales.salt;
  return distinct.length == 1 ? distinct.single : null;
}
