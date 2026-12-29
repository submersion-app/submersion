import 'package:submersion/features/dive_centers/domain/constants/dive_center_field.dart';
import 'package:submersion/features/dive_sites/domain/constants/site_field.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_enum_labels.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_field.dart';
import 'package:submersion/features/trips/domain/constants/trip_field.dart';

/// Conflict labels and value kinds for dive sites, trips, dive centers, tracks, species and tags (#694). Generated from a
/// reviewed column list; the coverage guard in
/// test/features/settings/presentation/conflicts/ keeps it complete.
final Map<String, ConflictField> siteTripFields = {
  'accessNotes': ConflictField(
    (l) => l.settings_conflict_field_accessNotes,
    FieldKind.longText,
  ),
  // A dive site's street address (issue #5073).
  'address': ConflictField(
    (l) => l.settings_conflict_field_address,
    FieldKind.longText,
  ),
  'affiliations': ConflictField(
    (l) => DiveCenterField.affiliations.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  // The number each agency gives a dive center (issue #5661).
  'affiliationNumbers': ConflictField(
    (l) => l.settings_conflict_field_affiliationNumbers,
    FieldKind.affiliationNumbers,
  ),
  'analyzedHe': ConflictField(
    (l) => l.settings_conflict_field_analyzedHe,
    FieldKind.percent,
  ),
  'analyzedO2': ConflictField(
    (l) => l.settings_conflict_field_analyzedO2,
    FieldKind.percent,
  ),
  'anchorLatitude': ConflictField(
    (l) => l.settings_conflict_field_anchorLatitude,
    FieldKind.latitude,
  ),
  'anchorLongitude': ConflictField(
    (l) => l.settings_conflict_field_anchorLongitude,
    FieldKind.longitude,
  ),
  'appliesToDives': ConflictField(
    (l) => l.settings_conflict_field_appliesToDives,
    FieldKind.boolean,
  ),
  'appliesToDocuments': ConflictField(
    (l) => l.settings_conflict_field_appliesToDocuments,
    FieldKind.boolean,
  ),
  'appliesToCenters': ConflictField(
    (l) => l.settings_conflict_field_appliesToCenters,
    FieldKind.boolean,
  ),
  'appliesToBuddies': ConflictField(
    (l) => l.settings_conflict_field_appliesToBuddies,
    FieldKind.boolean,
  ),
  // A buddy group's member row (issue #5814).
  'groupId': ConflictField(
    (l) => l.settings_conflict_field_groupId,
    FieldKind.reference,
  ),
  // Dive centre prices and trip cost lines (issue #5286).
  'amount': ConflictField(
    (l) => l.settings_conflict_field_amount,
    FieldKind.number,
  ),
  'pricesAsOf': ConflictField(
    (l) => l.settings_conflict_field_pricesAsOf,
    FieldKind.utcDate,
  ),
  'quantity': ConflictField(
    (l) => l.settings_conflict_field_quantity,
    FieldKind.number,
  ),
  'divesEach': ConflictField(
    (l) => l.settings_conflict_field_divesEach,
    FieldKind.number,
  ),
  'tripCostId': ConflictField(
    (l) => l.settings_conflict_field_tripCostId,
    FieldKind.reference,
  ),
  'unitAmount': ConflictField(
    (l) => l.settings_conflict_field_unitAmount,
    FieldKind.number,
  ),
  'paidOn': ConflictField(
    (l) => l.settings_conflict_field_paidOn,
    FieldKind.utcDate,
  ),
  'sourcePriceId': ConflictField(
    (l) => l.settings_conflict_field_sourcePriceId,
    FieldKind.shortText,
  ),
  'appliesToEquipment': ConflictField(
    (l) => l.settings_conflict_field_appliesToEquipment,
    FieldKind.boolean,
  ),
  'appliesToMedia': ConflictField(
    (l) => l.settings_conflict_field_appliesToMedia,
    FieldKind.boolean,
  ),
  'appliesToSites': ConflictField(
    (l) => l.settings_conflict_field_appliesToSites,
    FieldKind.boolean,
  ),
  'avgSpeed': ConflictField(
    (l) => l.settings_conflict_field_avgSpeed,
    FieldKind.speed,
  ),
  // The clock of a packed item's bag assignment (trip_equipment, #4945).
  'bagHlc': ConflictField(
    (l) => l.settings_conflict_field_bagHlc,
    FieldKind.opaque,
  ),
  'bearingDeg': ConflictField(
    (l) => l.settings_conflict_field_bearingDeg,
    FieldKind.number,
  ),
  'bodyOfWater': ConflictField(
    (l) => SiteField.bodyOfWater.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'bottleLabel': ConflictField(
    (l) => l.settings_conflict_field_bottleLabel,
    FieldKind.shortText,
  ),
  'cabinType': ConflictField(
    (l) => l.settings_conflict_field_cabinType,
    FieldKind.shortText,
  ),
  'capacity': ConflictField(
    (l) => l.settings_conflict_field_capacity,
    FieldKind.number,
  ),
  'color': ConflictField(
    (l) => l.settings_conflict_field_color,
    FieldKind.shortText,
  ),
  'commonName': ConflictField(
    (l) => l.settings_conflict_field_commonName,
    FieldKind.shortText,
  ),
  'completedAt': ConflictField(
    (l) => l.settings_conflict_field_completedAt,
    FieldKind.dateTime,
  ),
  // The built-in catalogue record a site was adopted from.
  'catalogueId': ConflictField(
    (l) => l.settings_conflict_field_catalogueId,
    FieldKind.shortText,
  ),
  // What a diver settled about catalogue records for a site.
  'catalogueAnswers': ConflictField(
    (l) => l.settings_conflict_field_catalogueAnswers,
    FieldKind.shortText,
  ),
  // A site's ISO country code (issue #4426).
  'countryCode': ConflictField(
    (l) => l.settings_conflict_field_countryCode,
    FieldKind.shortText,
  ),
  'cost': ConflictField(
    (l) => l.settings_conflict_field_cost,
    FieldKind.number,
  ),
  'currency': ConflictField(
    (l) => l.settings_conflict_field_currency,
    FieldKind.shortText,
  ),
  'date': ConflictField((l) => l.settings_conflict_field_date, FieldKind.date),
  'dayNumber': ConflictField(
    (l) => l.settings_conflict_field_dayNumber,
    FieldKind.number,
  ),
  'dayType': ConflictField(
    (l) => l.settings_conflict_field_dayType,
    FieldKind.enumValue,
    enumLabel: dayTypeLabeler,
  ),
  'depthMeters': ConflictField(
    (l) => l.settings_conflict_field_depthMeters,
    FieldKind.depth,
  ),
  'deviceName': ConflictField(
    (l) => l.settings_conflict_field_deviceName,
    FieldKind.shortText,
  ),
  'difficulty': ConflictField(
    (l) => SiteField.difficulty.localizedDisplayName(l),
    FieldKind.enumValue,
    enumLabel: siteDifficultyLabeler,
  ),
  'disembarkLatitude': ConflictField(
    (l) => l.settings_conflict_field_disembarkLatitude,
    FieldKind.latitude,
  ),
  'disembarkLongitude': ConflictField(
    (l) => l.settings_conflict_field_disembarkLongitude,
    FieldKind.longitude,
  ),
  'disembarkPort': ConflictField(
    (l) => l.settings_conflict_field_disembarkPort,
    FieldKind.shortText,
  ),
  'diversSharingCylinders': ConflictField(
    (l) => l.settings_conflict_field_diversSharingCylinders,
    FieldKind.number,
  ),
  'divesPerDayTarget': ConflictField(
    (l) => l.settings_conflict_field_divesPerDayTarget,
    FieldKind.number,
  ),
  'dueDate': ConflictField(
    (l) => l.settings_conflict_field_dueDate,
    FieldKind.date,
  ),
  'dueOffsetDays': ConflictField(
    (l) => l.settings_conflict_field_dueOffsetDays,
    FieldKind.number,
  ),
  'durationSeconds': ConflictField(
    (l) => l.settings_conflict_field_durationSeconds,
    FieldKind.durationSeconds,
  ),
  'email': ConflictField(
    (l) => DiveCenterField.email.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'embarkLatitude': ConflictField(
    (l) => l.settings_conflict_field_embarkLatitude,
    FieldKind.latitude,
  ),
  'embarkLongitude': ConflictField(
    (l) => l.settings_conflict_field_embarkLongitude,
    FieldKind.longitude,
  ),
  'embarkPort': ConflictField(
    (l) => l.settings_conflict_field_embarkPort,
    FieldKind.shortText,
  ),
  'endDate': ConflictField(
    (l) => TripField.endDate.localizedDisplayName(l),
    FieldKind.date,
  ),
  'endLatitude': ConflictField(
    (l) => l.settings_conflict_field_endLatitude,
    FieldKind.latitude,
  ),
  'endLongitude': ConflictField(
    (l) => l.settings_conflict_field_endLongitude,
    FieldKind.longitude,
  ),
  'endMode': ConflictField(
    (l) => l.settings_conflict_field_endMode,
    FieldKind.shortText,
  ),
  'endTime': ConflictField(
    (l) => l.settings_conflict_field_endTime,
    FieldKind.wallClock,
  ),
  'expectedDives': ConflictField(
    (l) => l.settings_conflict_field_expectedDives,
    FieldKind.number,
  ),
  'expectedRuntimeMinutes': ConflictField(
    (l) => l.settings_conflict_field_expectedRuntimeMinutes,
    FieldKind.durationMinutes,
  ),
  'fetchedAt': ConflictField(
    (l) => l.settings_conflict_field_fetchedAt,
    FieldKind.dateTime,
  ),
  'fillClosesAt': ConflictField(
    (l) => l.settings_conflict_field_fillClosesAt,
    FieldKind.timeOfDay,
  ),
  'fillOpensAt': ConflictField(
    (l) => l.settings_conflict_field_fillOpensAt,
    FieldKind.timeOfDay,
  ),
  'gearType': ConflictField(
    (l) => l.settings_conflict_field_gearType,
    FieldKind.enumValue,
    enumLabel: equipmentTypeLabeler,
  ),
  'hazards': ConflictField(
    (l) => SiteField.hazards.localizedDisplayName(l),
    FieldKind.longText,
  ),
  'headingOffsetDeg': ConflictField(
    (l) => l.settings_conflict_field_headingOffsetDeg,
    FieldKind.number,
  ),
  'heightMeters': ConflictField(
    (l) => l.settings_conflict_field_heightMeters,
    FieldKind.depth,
  ),
  'highTideHeight': ConflictField(
    (l) => l.settings_conflict_field_highTideHeight,
    FieldKind.depth,
  ),
  'highTideTime': ConflictField(
    (l) => l.settings_conflict_field_highTideTime,
    FieldKind.dateTime,
  ),
  'isDone': ConflictField(
    (l) => l.settings_conflict_field_isDone,
    FieldKind.boolean,
  ),
  'isPackage': ConflictField(
    (l) => l.settings_conflict_field_isPackage,
    FieldKind.boolean,
  ),
  'isPermanentlyClosed': ConflictField(
    (l) => l.diveCenters_label_permanentlyClosed,
    FieldKind.boolean,
  ),
  'isShared': ConflictField(
    (l) => l.settings_conflict_field_isShared,
    FieldKind.boolean,
  ),
  'island': ConflictField(
    (l) => SiteField.island.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'label': ConflictField(
    (l) => l.settings_conflict_field_label,
    FieldKind.shortText,
  ),
  'leadAdjustmentKg': ConflictField(
    (l) => l.settings_conflict_field_leadAdjustmentKg,
    FieldKind.weight,
  ),
  'linkMode': ConflictField(
    (l) => l.settings_conflict_field_linkMode,
    FieldKind.enumValue,
    enumLabel: navTrackLinkModeLabeler,
  ),
  'liveaboardName': ConflictField(
    (l) => TripField.liveaboardName.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'location': ConflictField(
    (l) => TripField.location.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'logo': ConflictField(
    (l) => l.settings_conflict_field_logo,
    FieldKind.opaque,
  ),
  'lowTideHeight': ConflictField(
    (l) => l.settings_conflict_field_lowTideHeight,
    FieldKind.depth,
  ),
  'lowTideTime': ConflictField(
    (l) => l.settings_conflict_field_lowTideTime,
    FieldKind.dateTime,
  ),
  // A site type to dive type mapping row: on adds the pair, off switches a
  // name match off (issue #2026).
  'linked': ConflictField(
    (l) => l.settings_conflict_field_linked,
    FieldKind.boolean,
  ),
  'material': ConflictField(
    (l) => l.settings_conflict_field_material,
    FieldKind.enumValue,
    enumLabel: tankMaterialLabeler,
  ),
  'maxSpeed': ConflictField(
    (l) => l.settings_conflict_field_maxSpeed,
    FieldKind.speed,
  ),
  // A dive site's own dive type list as stored JSON ids, chosen as a whole
  // (issue #2026).
  'diveTypeIds': ConflictField(
    (l) => l.settings_conflict_field_siteDiveTypeIds,
    FieldKind.opaque,
  ),
  'minDepth': ConflictField(
    (l) => SiteField.minDepth.localizedDisplayName(l),
    FieldKind.depth,
  ),
  'mooringNumber': ConflictField(
    (l) => SiteField.mooringNumber.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'note': ConflictField(
    (l) => l.settings_conflict_field_note,
    FieldKind.longText,
  ),
  'notedAt': ConflictField(
    (l) => l.settings_conflict_field_notedAt,
    FieldKind.dateTime,
  ),
  // A site's or dive center's opening hours as stored JSON, chosen whole.
  'openingHours': ConflictField(
    (l) => l.settings_conflict_field_openingHours,
    FieldKind.openingHours,
  ),
  'operatorName': ConflictField(
    (l) => l.settings_conflict_field_operatorName,
    FieldKind.shortText,
  ),
  'parkingInfo': ConflictField(
    (l) => l.settings_conflict_field_parkingInfo,
    FieldKind.longText,
  ),
  'photoPath': ConflictField(
    (l) => l.settings_conflict_field_photoPath,
    FieldKind.opaque,
  ),
  'plannedDives': ConflictField(
    (l) => l.settings_conflict_field_plannedDives,
    FieldKind.number,
  ),
  'pointCount': ConflictField(
    (l) => l.settings_conflict_field_pointCount,
    FieldKind.number,
  ),
  'points': ConflictField(
    (l) => l.settings_conflict_field_points,
    FieldKind.opaque,
  ),
  'portName': ConflictField(
    (l) => l.settings_conflict_field_portName,
    FieldKind.shortText,
  ),
  'postalCode': ConflictField(
    (l) => DiveCenterField.postalCode.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'pressure': ConflictField(
    (l) => l.settings_conflict_field_pressure,
    FieldKind.pressure,
  ),
  'rateOfChange': ConflictField(
    (l) => l.settings_conflict_field_rateOfChange,
    FieldKind.tideRate,
  ),
  'region': ConflictField(
    (l) => SiteField.region.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'resortName': ConflictField(
    (l) => TripField.resortName.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'returnFlightAt': ConflictField(
    (l) => l.settings_conflict_field_returnFlightAt,
    FieldKind.wallClock,
  ),
  'scaleFactor': ConflictField(
    (l) => l.settings_conflict_field_scaleFactor,
    FieldKind.number,
  ),
  'scientificName': ConflictField(
    (l) => l.settings_conflict_field_scientificName,
    FieldKind.shortText,
  ),
  'shoreBearingDeg': ConflictField(
    (l) => SiteField.shoreBearing.localizedDisplayName(l),
    FieldKind.number,
  ),
  'size': ConflictField(
    (l) => l.settings_conflict_field_size,
    FieldKind.shortText,
  ),
  'source': ConflictField(
    (l) => l.settings_conflict_field_source,
    FieldKind.shortText,
  ),
  'sourceFile': ConflictField(
    (l) => l.settings_conflict_field_sourceFile,
    FieldKind.opaque,
  ),
  'sourceMetadata': ConflictField(
    (l) => l.settings_conflict_field_sourceMetadata,
    FieldKind.opaque,
  ),
  'sourceRef': ConflictField(
    (l) => l.settings_conflict_field_sourceRef,
    FieldKind.shortText,
  ),
  'stampSvg': ConflictField(
    (l) => l.settings_conflict_field_stampSvg,
    FieldKind.opaque,
  ),
  'startDate': ConflictField(
    (l) => TripField.startDate.localizedDisplayName(l),
    FieldKind.date,
  ),
  'startTime': ConflictField(
    (l) => l.settings_conflict_field_startTime,
    FieldKind.wallClock,
  ),
  'stateProvince': ConflictField(
    (l) => DiveCenterField.stateProvince.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'street': ConflictField(
    (l) => DiveCenterField.street.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  'taxonomyClass': ConflictField(
    (l) => l.settings_conflict_field_taxonomyClass,
    FieldKind.shortText,
  ),
  'tideState': ConflictField(
    (l) => l.settings_conflict_field_tideState,
    FieldKind.enumValue,
    enumLabel: tideStateLabeler,
  ),
  'title': ConflictField(
    (l) => l.settings_conflict_field_title,
    FieldKind.shortText,
  ),
  'totalDistance': ConflictField(
    (l) => l.settings_conflict_field_totalDistance,
    FieldKind.geoDistance,
  ),
  'trimEndTime': ConflictField(
    (l) => l.settings_conflict_field_trimEndTime,
    FieldKind.wallClock,
  ),
  'trimStartTime': ConflictField(
    (l) => l.settings_conflict_field_trimStartTime,
    FieldKind.wallClock,
  ),
  'tripType': ConflictField(
    (l) => TripField.tripType.localizedDisplayName(l),
    FieldKind.enumValue,
    enumLabel: tripTypeLabeler,
  ),
  'trustFraction': ConflictField(
    (l) => l.settings_conflict_field_trustFraction,
    FieldKind.fraction,
  ),
  'tzOffsetMinutes': ConflictField(
    (l) => l.settings_conflict_field_tzOffsetMinutes,
    FieldKind.number,
  ),
  'verdict': ConflictField(
    (l) => l.settings_conflict_field_verdict,
    FieldKind.enumValue,
    enumLabel: rentalVerdictLabeler,
  ),
  'vesselName': ConflictField(
    (l) => l.settings_conflict_field_vesselName,
    FieldKind.shortText,
  ),
  'vesselType': ConflictField(
    (l) => l.settings_conflict_field_vesselType,
    FieldKind.shortText,
  ),
  // A trip's own visibility scale (issue #5543), on the labels the
  // diver's own scale uses.
  'visibilityExcellentM': ConflictField(
    (l) => l.settings_conflict_field_visibilityScaleExcellentM,
    FieldKind.distance,
  ),
  'visibilityGoodM': ConflictField(
    (l) => l.settings_conflict_field_visibilityScaleGoodM,
    FieldKind.distance,
  ),
  'visibilityModerateM': ConflictField(
    (l) => l.settings_conflict_field_visibilityScaleModerateM,
    FieldKind.distance,
  ),
  'visibilityScale': ConflictField(
    (l) => l.trips_edit_label_visibilityScale,
    FieldKind.enumValue,
    enumLabel: visibilityScalePresetLabeler,
    nullLabel: (l) => l.trips_visibilityScale_useDefault,
  ),
  'volumeLiters': ConflictField(
    (l) => l.settings_conflict_field_volumeLiters,
    FieldKind.volume,
  ),
  'website': ConflictField(
    (l) => DiveCenterField.website.localizedDisplayName(l),
    FieldKind.shortText,
  ),
  // A dive center's WhatsApp number (issue #5660).
  'whatsapp': ConflictField(
    (l) => DiveCenterField.whatsapp.localizedDisplayName(l),
    FieldKind.shortText,
  ),
};

/// Columns whose meaning depends on the entity, keyed `entity.column`.
final Map<String, ConflictField> siteTripOverrides = {
  // Shared site libraries (issue #2567).
  'diveSites.sharedLibraryId': ConflictField(
    (l) => l.settings_conflict_field_sharedLibrary,
    FieldKind.shortText,
  ),
  'sharedLibraryMemberships.libraryId': ConflictField(
    (l) => l.settings_conflict_field_sharedLibrary,
    FieldKind.shortText,
  ),
  'sharedLibraryMemberships.memberId': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryMember,
    FieldKind.shortText,
  ),
  'sharedLibraryMemberships.displayName': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryDisplayName,
    FieldKind.shortText,
  ),
  'sharedLibraryMemberships.libraryName': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryName,
    FieldKind.shortText,
  ),
  'sharedLibraryMemberships.backendKind': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryBackend,
    FieldKind.shortText,
  ),
  'sharedLibraryMemberships.locationHint': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryLocation,
    FieldKind.shortText,
  ),
  // Keys: opaque, so a conflict never shows them.
  'sharedLibraryMemberships.signingPublicKey': ConflictField(
    (l) => l.settings_conflict_field_sharedLibrarySigningKey,
    FieldKind.opaque,
  ),
  'sharedLibraryMemberships.signingPrivateKey': ConflictField(
    (l) => l.settings_conflict_field_sharedLibrarySigningKey,
    FieldKind.opaque,
  ),
  'sharedLibraryMemberships.libraryKeyId': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryKey,
    FieldKind.opaque,
  ),
  'sharedLibraryMemberships.libraryKey': ConflictField(
    (l) => l.settings_conflict_field_sharedLibraryKey,
    FieldKind.opaque,
  ),
  'checklistTemplateItems.category': ConflictField(
    (l) => l.settings_conflict_field_checklistTemplateItems_category,
    FieldKind.shortText,
  ),
  'siteFeatures.type': ConflictField(
    (l) => l.settings_conflict_field_siteFeatures_type,
    FieldKind.enumValue,
    enumLabel: siteFeatureTypeLabeler,
  ),
  'species.category': ConflictField(
    (l) => l.settings_conflict_field_species_category,
    FieldKind.enumValue,
    enumLabel: speciesCategoryLabeler,
  ),
  'tripChecklistItems.category': ConflictField(
    (l) => l.settings_conflict_field_tripChecklistItems_category,
    FieldKind.shortText,
  ),
  'diveCenterPrices.kind': ConflictField(
    (l) => l.settings_conflict_field_priceKind,
    FieldKind.enumValue,
    enumLabel: priceKindLabeler,
  ),
  'diveCenterPrices.unit': ConflictField(
    (l) => l.settings_conflict_field_priceUnit,
    FieldKind.enumValue,
    enumLabel: priceUnitLabeler,
  ),
  'tripCosts.kind': ConflictField(
    (l) => l.settings_conflict_field_priceKind,
    FieldKind.enumValue,
    enumLabel: priceKindLabeler,
  ),
  'tripCosts.status': ConflictField(
    (l) => l.settings_conflict_field_costStatus,
    FieldKind.enumValue,
    enumLabel: tripCostStatusLabeler,
  ),
  'tripCylinderEvents.kind': ConflictField(
    (l) => l.settings_conflict_field_tripCylinderEvents_kind,
    FieldKind.enumValue,
    enumLabel: tripCylinderEventKindLabeler,
  ),
  'tripCylinderEvents.occurredAt': ConflictField(
    (l) => l.settings_conflict_field_occurredAt,
    FieldKind.wallClock,
  ),
  'tripDayWeather.date': ConflictField(
    (l) => l.settings_conflict_field_date,
    FieldKind.utcDate,
  ),
  'tripSiteWishes.checkedOffAt': ConflictField(
    (l) => l.settings_conflict_field_checkedOffAt,
    FieldKind.dateTime,
  ),
  'tripCourses.days': ConflictField(
    (l) => l.settings_conflict_field_tripCourses_days,
    FieldKind.dayList,
  ),
};
