import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/uddf/uddf_buddy_name_suffixes.dart';
import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/constants/enums.dart' hide Visibility;
import 'package:submersion/core/constants/enums.dart' as enums;
import 'package:submersion/core/services/export/models/currency_backup_data.dart';
import 'package:submersion/core/services/export/models/export_service_record.dart';
import 'package:submersion/core/services/export/uddf/uddf_sighting_amount.dart';
import 'package:submersion/core/services/export/uddf/uddf_certification_currency.dart';
import 'package:submersion/core/services/export/uddf/uddf_computer_tissue.dart';
import 'package:submersion/core/services/export/uddf/uddf_sighting_time.dart';
import 'package:submersion/core/services/export/uddf/uddf_swell_range.dart';
import 'package:submersion/core/services/export/uddf/uddf_visibility_range.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_custom_fields.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_durations.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_logistics.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_weather.dart';
import 'package:submersion/core/services/export/uddf/uddf_fill_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_gas_mix_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_gear_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_participant_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_rebreather_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_removed_cylinders.dart';
import 'package:submersion/core/services/export/uddf/uddf_service_clock_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_site_classification_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_site_feature_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_source_attribution.dart';
import 'package:submersion/core/services/export/uddf/uddf_streamed_sections.dart';
import 'package:submersion/core/services/export/uddf/uddf_tag_writers.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank_pressure_export.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_observation.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/services/equipment_sale.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_dive_type_link.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';

/// Static XML builder methods for comprehensive UDDF export.
///
/// These methods build individual XML elements for sites, dives,
/// and application data sections of the UDDF document.
class UddfExportBuilders {
  static void buildSiteElement(
    XmlBuilder builder,
    DiveSite site, {
    List<String> siteTypeIds = const [],
    List<String> tagIds = const [],
    List<SiteFeature> siteFeatures = const [],
  }) {
    builder.element(
      'site',
      attributes: {'id': 'site_${site.id}'},
      nest: () {
        builder.element('name', nest: site.name);
        if (site.location != null) {
          builder.element(
            'geography',
            nest: () {
              builder.element(
                'latitude',
                nest: site.location!.latitude.toString(),
              );
              builder.element(
                'longitude',
                nest: site.location!.longitude.toString(),
              );
            },
          );
        }
        if (site.country != null) {
          builder.element('country', nest: site.country);
        }
        if (site.region != null) {
          builder.element('state', nest: site.region);
        }
        if (site.minDepth != null) {
          builder.element('minimumdepth', nest: site.minDepth.toString());
        }
        if (site.maxDepth != null) {
          builder.element('maximumdepth', nest: site.maxDepth.toString());
        }
        if (site.difficulty != null) {
          builder.element('difficulty', nest: site.difficulty!.name);
        }
        if (site.rating != null) {
          builder.element('siterating', nest: site.rating.toString());
        }
        if (site.altitude != null) {
          builder.element('sitealtitude', nest: site.altitude.toString());
        }
        if (site.hazards != null && site.hazards!.isNotEmpty) {
          builder.element('hazards', nest: site.hazards);
        }
        if (site.accessNotes != null && site.accessNotes!.isNotEmpty) {
          builder.element('accessnotes', nest: site.accessNotes);
        }
        if (site.mooringNumber != null && site.mooringNumber!.isNotEmpty) {
          builder.element('mooringnumber', nest: site.mooringNumber);
        }
        // Magnetic degrees, as the diver read them (issue #5686).
        if (site.shoreBearingDeg != null) {
          builder.element(
            'siteshorebearing',
            nest: site.shoreBearingDeg.toString(),
          );
        }
        if (site.parkingInfo != null && site.parkingInfo!.isNotEmpty) {
          builder.element('parkinginfo', nest: site.parkingInfo);
        }
        // Contact details and opening hours (issue #5073), in Submersion's
        // own elements; UDDF's <address> belongs to people, not sites.
        // The pretty-printed file reflows text, so the address's lines are
        // joined to stay readable as one.
        for (final (element, value) in [
          (
            'siteaddress',
            site.address
                ?.split(RegExp(r'\s*\n\s*'))
                .where((line) => line.trim().isNotEmpty)
                .join(', '),
          ),
          ('sitephone', site.phone),
          ('siteemail', site.email),
          ('sitewebsite', site.website),
        ]) {
          if (value != null && value.trim().isNotEmpty) {
            builder.element(element, nest: value);
          }
        }
        final openingHours = encodeOpeningHours(site.openingHours);
        if (openingHours != null) {
          builder.element('openinghours', nest: openingHours);
        }
        // The built-in catalogue record the site was adopted from. Nothing
        // else in the file can rebuild it.
        if (site.catalogueId != null && site.catalogueId!.isNotEmpty) {
          builder.element('catalogueid', nest: site.catalogueId);
        }
        // What the diver settled about catalogue records for the site:
        // like the link, nothing else in the file can rebuild it.
        final catalogueAnswers = site.catalogueAnswers.encode();
        if (catalogueAnswers != null) {
          builder.element('catalogueanswers', nest: catalogueAnswers);
        }
        if (site.description.isNotEmpty) {
          builder.element('notes', nest: site.description);
        }
        if (site.notes.isNotEmpty && site.notes != site.description) {
          builder.element('sitenotesadditional', nest: site.notes);
        }
        UddfSiteClassificationWriters.writeSiteRefs(
          builder,
          siteTypeIds: siteTypeIds,
          tagIds: tagIds,
        );
        UddfSiteClassificationWriters.writeSiteDiveTypes(
          builder,
          site.diveTypeIds,
        );
        UddfSiteFeatureWriters.writeSiteFeatures(builder, siteFeatures);
      },
    );
  }

  /// A dive's own entry or exit fix, as `<{side}latitude>` and
  /// `<{side}longitude>` (the names the `<source>` record already uses).
  ///
  /// UDDF has coordinates only under `<divesite><geography>`, so these are
  /// custom elements like `entrytype` and `exittype` beside them. They are
  /// the only place a fix that lives on the dive row alone (GPS track
  /// matching, a manual edit) reaches the file at all; without them a
  /// restore drops it (#1735). Both exporters call this so neither can drift.
  static void buildDiveGpsElements(
    XmlBuilder builder,
    String side,
    GeoPoint? fix,
  ) {
    if (fix == null) return;
    builder.element('${side}latitude', nest: fix.latitude.toString());
    builder.element('${side}longitude', nest: fix.longitude.toString());
  }

  static void buildDiveElement(
    XmlBuilder builder,
    Dive dive,
    List<Buddy>? buddies,
    List<BuddyWithRole> diveBuddyList,
    List<Tag> diveTags,
    List<ProfileEvent> profileEvents,
    List<DiveWeight> diveWeights,
    List<Trip>? trips,
    List<GasSwitchWithTank> gasSwitches, {
    Map<String, List<TankPressurePoint>>? tankPressures,
    List<DiveSourceExport> sources = const [],
    // The dive's stored removed_cylinders record (issue #5520).
    String? removedCylinders,
  }) {
    // Find the trip this dive belongs to
    Trip? diveTrip;
    if (trips != null && dive.tripId != null) {
      diveTrip = trips.cast<Trip?>().firstWhere(
        (t) => t?.id == dive.tripId,
        orElse: () => null,
      );
    }

    builder.element(
      'dive',
      attributes: {'id': 'dive_${dive.id}'},
      nest: () {
        // Information before dive
        builder.element(
          'informationbeforedive',
          nest: () {
            builder.element('datetime', nest: dive.dateTime.toIso8601String());
            if (dive.diveNumber != null) {
              builder.element('divenumber', nest: dive.diveNumber.toString());
            }
            if (dive.effectiveName != null) {
              // Custom dive-name extension (not UDDF standard, consistent
              // with the existing custom elements in informationbeforedive).
              builder.element('divename', nest: dive.effectiveName);
            }
            if (dive.entryTime != null) {
              builder.element(
                'entrytime',
                nest: dive.entryTime!.toIso8601String(),
              );
            }
            if (dive.airTemp != null) {
              builder.element(
                'airtemperature',
                nest: (dive.airTemp! + 273.15).toString(),
              );
            }
            // The effective altitude, as the water type below: a reader
            // of the file has no site fallback (issue #5040).
            if (dive.effectiveAltitude != null) {
              builder.element(
                'altitude',
                nest: dive.effectiveAltitude.toString(),
              );
            }
            if (dive.surfacePressure != null) {
              // UDDF stores pressure in Pascal (bar * 100000)
              builder.element(
                'atmosphericpressure',
                nest: (dive.surfacePressure! * 100000).toString(),
              );
            }
            // Custom weather extension elements (not UDDF standard, but
            // consistent with existing custom elements in informationbeforedive)
            UddfDiveWeather.write(builder, dive);
            // Surface interval before dive
            if (dive.surfaceInterval != null) {
              builder.element(
                'surfaceintervalbeforedive',
                nest: () {
                  builder.element(
                    'passedtime',
                    nest: dive.surfaceInterval!.inSeconds.toString(),
                  );
                },
              );
            }
            // Link to gradient factors decomodel if set
            if (dive.gradientFactorLow != null &&
                dive.gradientFactorHigh != null) {
              builder.element(
                'link',
                attributes: {
                  'ref':
                      'gf_${dive.gradientFactorLow}_${dive.gradientFactorHigh}',
                },
              );
            }
            if (dive.site != null) {
              builder.element(
                'link',
                attributes: {'ref': 'site_${dive.site!.id}'},
              );
            }
            // Link to trip
            if (diveTrip != null) {
              builder.element(
                'link',
                attributes: {'ref': 'trip_${diveTrip.id}'},
              );
            }
            // Export guides/divemasters/instructors in the divemaster field
            UddfParticipantWriters.writeLeaders(builder, dive, diveBuddyList);
            if (dive.diveCenter != null) {
              builder.element(
                'link',
                attributes: {'ref': 'center_${dive.diveCenter!.id}'},
              );
            }
            for (final typeId in dive.diveTypeIds) {
              builder.element('divetype', nest: typeId);
            }
            // Dive mode (oc, ccr, scr)
            if (dive.diveMode != DiveMode.oc) {
              builder.element('divemode', nest: dive.diveMode.name);
            }
            // Planned dive flag
            if (dive.isPlanned) {
              builder.element('isplanned', nest: 'true');
            }
            // Draft dive flag (issue #637): restored without it, a draft
            // would count in the totals with no readings.
            if (dive.isDraft) {
              builder.element('isdraft', nest: 'true');
            }
            buildDiverRole(builder, dive);
            // Course associations, one link per course (#2515)
            for (final courseId in dive.courseIds) {
              builder.element('link', attributes: {'ref': 'course_$courseId'});
            }
            if (dive.effectiveEntryMethod != null) {
              builder.element(
                'entrytype',
                nest: dive.effectiveEntryMethod!.name,
              );
            }
            buildDiveGpsElements(builder, 'entry', dive.entryLocation);
            // Link to buddy records in diver section
            UddfParticipantWriters.writeLinks(builder, diveBuddyList);
            // Equipment used on this dive (including dive computer)
            UddfGearWriters.writeEquipmentUsed(builder, dive);
          },
        );

        // Samples (dive profile): only what was recorded. <samples> is
        // optional in UDDF 3.2.1, so a dive without a profile writes none
        // rather than an invented one a restore would store (issue #1874).
        if (dive.profile.isNotEmpty) {
          builder.element(
            'samples',
            nest: () {
              final startMix = startMixId(dive);
              for (final (index, point) in dive.profile.indexed) {
                builder.element(
                  'waypoint',
                  nest: () {
                    builder.element(
                      'divetime',
                      nest: point.timestamp.toString(),
                    );
                    builder.element('depth', nest: point.depth.toString());
                    // The starting mix rides on the first recorded sample. A
                    // separate (0 s, 0 m) waypoint for it came back from
                    // every restore as an extra sample.
                    if (index == 0 && startMix != null) {
                      builder.element(
                        'switchmix',
                        attributes: {'ref': startMix},
                      );
                    }
                    if (point.temperature != null) {
                      builder.element(
                        'temperature',
                        nest: (point.temperature! + 273.15).toString(),
                      );
                    }
                    if (tankPressures != null) {
                      for (final entry in tankPressures.entries) {
                        final pressure =
                            UddfSourceAttribution.findPressureAtTimestamp(
                              entry.value,
                              point.timestamp,
                            );
                        if (pressure != null) {
                          builder.element(
                            'tankpressure',
                            attributes: {'ref': 'tank_${entry.key}'},
                            nest: (pressure * 100000).toString(),
                          );
                        }
                      }
                    }
                    if (point.heartRate != null) {
                      builder.element(
                        'heartrate',
                        nest: point.heartRate.toString(),
                      );
                    }
                    // CCR/SCR setpoint, loop ppO2 and cell readings
                    UddfRebreatherWriters.writeSample(builder, point);
                    // Computer-reported GF99 (UDDF 3.2 waypoint child).
                    if (point.gf99 != null) {
                      builder.element(
                        'gradientfactor',
                        nest: point.gf99.toString(),
                      );
                    }
                  },
                );
              }
            },
          );
        }

        // Tank data (complete tank information)
        writeTankData(builder, dive, includeHandSetFields: true);

        // Rebreather configuration (CCR/SCR data)
        UddfRebreatherWriters.writeConfiguration(builder, dive);

        // Information after dive
        builder.element(
          'informationafterdive',
          nest: () {
            if (dive.exitTime != null) {
              builder.element(
                'exittime',
                nest: dive.exitTime!.toIso8601String(),
              );
            }
            if (dive.maxDepth != null) {
              builder.element('greatestdepth', nest: dive.maxDepth.toString());
            }
            if (dive.avgDepth != null) {
              builder.element('averagedepth', nest: dive.avgDepth.toString());
            }
            UddfDiveDurations.write(builder, dive);
            if (dive.waterTemp != null) {
              builder.element(
                'lowesttemperature',
                nest: (dive.waterTemp! + 273.15).toString(),
              );
            }
            if (visibilityForUddf(dive) case final vis?) {
              builder.element('visibility', nest: vis);
            }
            if (dive.rating != null) {
              builder.element(
                'rating',
                nest: () {
                  builder.element('ratingvalue', nest: dive.rating.toString());
                },
              );
            }
            // Conditions
            if (dive.effectiveWaterType != null) {
              builder.element('watertype', nest: dive.effectiveWaterType!.name);
            }
            if (dive.currentDirection != null) {
              builder.element(
                'currentdirection',
                nest: dive.currentDirection!.name,
              );
            }
            if (dive.currentStrength != null) {
              builder.element(
                'currentstrength',
                nest: dive.currentStrength!.name,
              );
            }
            if (dive.swellHeight != null) {
              builder.element('swellheight', nest: dive.swellHeight.toString());
            }
            if (dive.exposureProtection != null) {
              builder.element(
                'exposureprotection',
                nest: dive.exposureProtection!.name,
              );
            }
            if (dive.exitMethod != null) {
              builder.element('exittype', nest: dive.exitMethod!.name);
            }
            UddfDiveLogistics.write(builder, dive);
            buildDiveGpsElements(builder, 'exit', dive.exitLocation);
            // Weight system
            if (dive.weightAmount != null) {
              builder.element(
                'weightused',
                nest: () {
                  builder.element('amount', nest: dive.weightAmount.toString());
                  if (dive.weightType != null) {
                    builder.element('type', nest: dive.weightType!.name);
                  }
                },
              );
            }
            // Sightings
            if (dive.sightings.isNotEmpty) {
              builder.element(
                'sightings',
                nest: () {
                  for (final sighting in dive.sightings) {
                    builder.element(
                      'sighting',
                      attributes: {
                        'speciesref': 'species_${sighting.speciesId}',
                        ...UddfSightingAmount.attributes(sighting.amount),
                        ...UddfSightingTime.attributes(sighting.seenAtSeconds),
                      },
                      nest: () {
                        if (sighting.notes.isNotEmpty) {
                          builder.element('notes', nest: sighting.notes);
                        }
                      },
                    );
                  }
                },
              );
            }
            if (dive.notes.isNotEmpty) {
              builder.element(
                'notes',
                nest: () {
                  builder.element('para', nest: dive.notes);
                },
              );
            }
            // App-specific dive metadata
            if (dive.isFavorite) {
              builder.element('isfavorite', nest: 'true');
            }
            // Statistics exclusion (#526 / #1272). App-specific, like
            // isfavorite: another application's UDDF omits these and imports
            // as included, which is the right default.
            if (dive.excludedFromStats) {
              builder.element('excludedfromstats', nest: 'true');
            }
            if (dive.excludedFromGasStats) {
              builder.element('excludedfromgasstats', nest: 'true');
            }
            // The diver-owned switch list (issue #32): without it a
            // restored dive's next re-parse would delete their switches.
            if (dive.gasSwitchesEdited) {
              builder.element('gasswitchesedited', nest: 'true');
            }
            // The values the diver set by hand (issue #4909): without them
            // a restored dive's next re-parse would overwrite those values.
            final handSetFields = dive.handSetFields;
            if (handSetFields != null && handSetFields.isNotEmpty) {
              builder.element('handsetfields', nest: handSetFields);
            }
            // The correction for the camera's clock (issue #4539): without
            // it a restored dive's media goes back to where the camera put
            // it.
            if (dive.mediaTimeOffsetSeconds != 0) {
              builder.element(
                'mediatimeoffset',
                nest: dive.mediaTimeOffsetSeconds.toString(),
              );
            }
            // The cylinders the diver removed (issue #5520): without them a
            // restored dive's next re-parse pairs a removed computer
            // cylinder onto whatever now sits at its order.
            UddfRemovedCylinders.write(builder, removedCylinders, sources);
            if (dive.photoIds.isNotEmpty) {
              builder.element(
                'photos',
                nest: () {
                  for (final photoId in dive.photoIds) {
                    builder.element('photoref', nest: photoId);
                  }
                },
              );
            }
            // Export regular buddies in the buddy field for compatibility
            UddfParticipantWriters.writeInlineBuddies(
              builder,
              dive,
              diveBuddyList,
            );
            // Export additional weights (app-specific, beyond single weight)
            if (diveWeights.isNotEmpty) {
              builder.element(
                'weights',
                nest: () {
                  for (final weight in diveWeights) {
                    builder.element(
                      'weight',
                      nest: () {
                        builder.element(
                          'amount',
                          nest: weight.amountKg.toString(),
                        );
                        builder.element('type', nest: weight.weightType.name);
                        if (weight.notes.isNotEmpty) {
                          builder.element('notes', nest: weight.notes);
                        }
                        if (weight.label.isNotEmpty) {
                          builder.element('label', nest: weight.label);
                        }
                        // App-specific; absent means both sides (#5028).
                        if (weight.side != null) {
                          builder.element('side', nest: weight.side!.name);
                        }
                      },
                    );
                  }
                },
              );
            }
            // Export tags (app-specific)
            if (diveTags.isNotEmpty) {
              builder.element(
                'tags',
                nest: () {
                  for (final tag in diveTags) {
                    builder.element('tagref', nest: 'tag_${tag.id}');
                  }
                },
              );
            }
            // User-defined key:value fields (app-specific).
            UddfDiveCustomFields.write(builder, dive);
            // Export profile events (app-specific)
            if (profileEvents.isNotEmpty) {
              builder.element(
                'profileevents',
                nest: () {
                  for (final event in profileEvents) {
                    builder.element(
                      'event',
                      nest: () {
                        builder.element(
                          'time',
                          nest: event.timestamp.toString(),
                        );
                        builder.element(
                          'eventtype',
                          nest: event.eventType.name,
                        );
                        // The row id and who authored it, so a restore
                        // brings an annotation back under the id its Notes
                        // link names (#4109).
                        builder.element('id', nest: event.id);
                        builder.element('source', nest: event.source.name);
                        builder.element('severity', nest: event.severity.name);
                        if (event.depth != null) {
                          builder.element(
                            'depth',
                            nest: event.depth.toString(),
                          );
                        }
                        if (event.value != null) {
                          builder.element(
                            'value',
                            nest: event.value.toString(),
                          );
                        }
                        if (event.description != null) {
                          builder.element(
                            'description',
                            nest: event.description,
                          );
                        }
                        if (event.tankId != null) {
                          builder.element('tankref', nest: event.tankId);
                        }
                        // The computer that logged it, named as a gas
                        // switch names its own: a restore without it read
                        // every event as the primary computer's.
                        UddfSourceAttribution.writeSwitchComputer(
                          builder,
                          event.computerId,
                          sources,
                        );
                      },
                    );
                  }
                },
              );
            }
            buildGasSwitches(builder, gasSwitches, sources);
          },
        );
      },
    );
  }

  /// Writes [gasSwitches], the source data from dive computers, for a dive
  /// with [sources]. Shared by the full backup and the dives-only export;
  /// writes nothing for a dive with none.
  static void buildGasSwitches(
    XmlBuilder builder,
    List<GasSwitchWithTank> gasSwitches,
    List<DiveSourceExport> sources,
  ) {
    if (gasSwitches.isEmpty) return;
    builder.element(
      'gasswitches',
      nest: () {
        for (final gs in gasSwitches) {
          builder.element(
            'gasswitch',
            nest: () {
              builder.element('time', nest: gs.timestamp.toString());
              if (gs.depth != null) {
                builder.element('depth', nest: gs.depth.toString());
              }
              builder.element('tankref', nest: gs.tankId);
              builder.element('gasmix', nest: gs.gasMix);
              builder.element('o2fraction', nest: gs.o2Fraction.toString());
              if (gs.heFraction > 0) {
                builder.element('hefraction', nest: gs.heFraction.toString());
              }
              UddfSourceAttribution.writeSwitchComputer(
                builder,
                gs.gasSwitch.computerId,
                sources,
              );
            },
          );
        }
      },
    );
  }

  /// The logbook owner's own roles on [dive], one custom `<diverrole>`
  /// element each inside `informationbeforedive` (not UDDF standard), in
  /// DiveRoleSet order (issue #1221); an older reader takes the first, the
  /// primary role. Each holds the dive role id verbatim; a custom role's
  /// definition travels in the `<diveroles>` block of a full backup. Shared
  /// by the full and the dives-only dive builders.
  static void buildDiverRole(XmlBuilder builder, Dive dive) {
    for (final roleId in dive.diverRoleIds) {
      if (roleId.isNotEmpty) builder.element('diverrole', nest: roleId);
    }
  }

  static bool _hasProvenance(GearLink g) =>
      g.viaEquipmentId != null || g.viaSetId != null;

  static void buildApplicationData(
    XmlBuilder builder, {
    List<EquipmentItem>? equipment,
    // Each item's tag ids (issue #1942); an item absent from it writes none.
    Map<String, List<String>> equipmentTagIdsByItem = const {},
    List<Certification>? certifications,
    // The backup's buddies, whose name suffixes have no UDDF element
    // (issue #5795). Left null by an export shared with other people.
    List<Buddy>? buddies,
    // Certification currency rows (issue #2267); built-ins are dropped.
    CurrencyBackupData currency = const CurrencyBackupData(),
    // Names custom agencies and levels on export (issue #690).
    CertificationCatalog? certificationCatalog,
    List<DiveCenter>? diveCenters,
    List<Species>? species,
    List<ServiceRecord>? serviceRecords,
    List<EquipmentObservation>? observations,
    // Cylinder fills (issue #2651): keyed by passport id, so a section of
    // their own rather than a child of the item.
    List<CylinderFill>? fills,
    // The diver's custom service kinds and each item's service clocks
    // (issue #2651); an item absent from the map writes none.
    List<ServiceKind>? serviceKinds,
    Map<String, List<ServiceSchedule>> serviceSchedulesByItem = const {},
    Map<String, String>? settings,
    Diver? owner,
    List<Tag>? tags,
    List<DiveTypeEntity>? customDiveTypes,
    List<SiteTypeEntity>? customSiteTypes,
    List<SiteTypeDiveTypeLink>? siteTypeDiveTypeLinks,
    List<DiveRole>? customDiveRoles,
    List<DiveComputer>? diveComputers,
    List<EquipmentSet>? equipmentSets,
    List<Trip>? trips,
    List<Course>? courses,
    List<DiveSourceExport>? dataSources,
    Map<String, String?> dataSourceDumps = const {},
    // Whether each <source> names its computer and file; see
    // [buildDataSources].
    bool includeSourceIdentity = true,
    // The dives whose tank rows, tank pressure series and depth series the
    // per-source blocks beside <datasources> attribute (issues #2492, #3965),
    // and the pressure series; the depth series ride on [dataSources].
    // A dive with fewer than two [dataSources] entries writes no depth series,
    // and a pressure series only when its waypoints cannot hold it (#3917).
    List<Dive> attributedDives = const [],
    Map<String, DiveTankPressureExport> diveTankPressures = const {},
    List<EquipmentComponent>? components,
    List<Dive>? gearLinkDives,
    Map<String, List<BuddyWithRole>>? diveBuddies,
    // The dives whose computer-reported tissue state goes in the
    // <computertissue> block (issue #2557); a dive without any writes none.
    List<Dive>? computerTissueDives,
    // Every exported dive, read for its band picks: a visibility range goes
    // in the <visibilityranges> block (issue #3226) and a swell range in the
    // <swellranges> block (issue #5197); a dive without one writes none.
    List<Dive>? bandPickDives,
    // A streamed backup (issue #4249) has already written the sections that
    // carry the dives' recordings: the computer tissue, the data sources and
    // the attribution blocks. When given, those go in as its slots, and
    // [computerTissueDives], [dataSources] and [attributedDives] are not read.
    UddfStreamedSections? streamed,
    // A file shared with other people carries no purchase date, price or
    // currency on its items; a backup keeps them.
    bool omitPurchaseDetails = false,
    // Only a full backup writes each item's tag identity and its clock list
    // (issue #2651). A shared file must not hand the reader the sender's
    // cylinder tags, and an empty clock list tells a restore to remove the
    // default clocks of the gear it creates.
    bool backup = false,
  }) {
    final catalog = certificationCatalog ?? CertificationCatalog.builtInOnly;
    // Gear provenance per dive (issue #1487): only rows attached through
    // an assembly or applied from a set are worth a link; the standard
    // <equipmentused> list already names every item.
    final linkDives = [
      for (final d in gearLinkDives ?? const <Dive>[])
        if (d.gear.any(_hasProvenance)) d,
    ];
    // Exact per-dive roles (issue #1737): the standard sections flatten
    // every leader into <divemaster> text and every other role into a
    // plain buddy link, so each row whose role is not plain buddy is
    // recorded here to be restored exactly.
    final roleRows = <String, List<BuddyWithRole>>{
      for (final entry in (diveBuddies ?? const {}).entries)
        if (entry.value
                .where(
                  (b) =>
                      b.roleIds.length > 1 ||
                      b.primaryRole.id != DiveRole.buddyId,
                )
                .toList()
            case final rows when rows.isNotEmpty)
          entry.key: rows,
    };
    final hasData =
        (equipment?.isNotEmpty ?? false) ||
        (components?.isNotEmpty ?? false) ||
        linkDives.isNotEmpty ||
        roleRows.isNotEmpty ||
        (computerTissueDives?.any(UddfComputerTissue.hasData) ?? false) ||
        (bandPickDives?.any(UddfVisibilityRange.hasData) ?? false) ||
        (bandPickDives?.any(UddfSwellRange.hasData) ?? false) ||
        (certifications?.isNotEmpty ?? false) ||
        !currency.isEmpty ||
        (diveCenters?.isNotEmpty ?? false) ||
        (species?.isNotEmpty ?? false) ||
        (serviceRecords?.isNotEmpty ?? false) ||
        (observations?.isNotEmpty ?? false) ||
        (fills?.isNotEmpty ?? false) ||
        (serviceKinds?.isNotEmpty ?? false) ||
        (settings?.isNotEmpty ?? false) ||
        owner != null ||
        (tags?.isNotEmpty ?? false) ||
        (customDiveTypes?.isNotEmpty ?? false) ||
        (customSiteTypes?.any((t) => !t.isBuiltIn) ?? false) ||
        (siteTypeDiveTypeLinks?.isNotEmpty ?? false) ||
        (customDiveRoles?.isNotEmpty ?? false) ||
        (diveComputers?.isNotEmpty ?? false) ||
        (equipmentSets?.isNotEmpty ?? false) ||
        (trips?.isNotEmpty ?? false) ||
        (courses?.isNotEmpty ?? false) ||
        // Without this a logbook whose only extra payload is its data source
        // records would write no <applicationdata> at all, and the dumps in
        // <divecomputercontrol> would lose their descriptors.
        (dataSources?.isNotEmpty ?? false) ||
        // A backup whose only extra payload is a buddy's name suffix
        // (issue #5795).
        (buddies?.any((b) => Buddy.normalizeNameSuffix(b.nameSuffix) != null) ??
            false) ||
        UddfSourceAttribution.hasSeries(
          dives: attributedDives,
          pressures: diveTankPressures,
          sources: dataSources ?? const [],
        ) ||
        (streamed?.hasApplicationData ?? false);

    if (!hasData) return;

    // Check-ins grouped by item once, in their list order, so each item
    // looks its own up instead of scanning every check-in in the logbook.
    final observationsByItem = <String, List<EquipmentObservation>>{};
    for (final o in observations ?? const <EquipmentObservation>[]) {
      (observationsByItem[o.equipmentId] ??= []).add(o);
    }
    // An item's parent is referenced only when it is declared here too, so
    // a file carrying some items never points at one it left out.
    final itemIds = {
      for (final i in equipment ?? const <EquipmentItem>[]) i.id,
    };

    builder.element(
      'applicationdata',
      nest: () {
        builder.element(
          'submersion',
          attributes: {'version': '1.0'},
          nest: () {
            // Equipment
            if (equipment != null && equipment.isNotEmpty) {
              builder.element(
                'equipment',
                nest: () {
                  // Only Sold gear has a sale (issue #6254).
                  for (final item in equipment.map(withSaleRules)) {
                    builder.element(
                      'item',
                      attributes: {'id': 'equip_${item.id}'},
                      nest: () {
                        builder.element('name', nest: item.name);
                        builder.element('type', nest: item.type.name);
                        if (item.brand != null) {
                          builder.element('brand', nest: item.brand);
                        }
                        if (item.model != null) {
                          builder.element('model', nest: item.model);
                        }
                        if (item.serialNumber != null) {
                          builder.element(
                            'serialnumber',
                            nest: item.serialNumber,
                          );
                        }
                        if (item.size != null) {
                          builder.element('size', nest: item.size);
                        }
                        builder.element('status', nest: item.status.name);
                        if (!omitPurchaseDetails && item.purchaseDate != null) {
                          builder.element(
                            'purchasedate',
                            nest: item.purchaseDate!.toIso8601String(),
                          );
                        }
                        if (!omitPurchaseDetails &&
                            item.purchasePrice != null) {
                          builder.element(
                            'purchaseprice',
                            nest: item.purchasePrice.toString(),
                          );
                          builder.element(
                            'purchasecurrency',
                            nest: item.purchaseCurrency,
                          );
                        }
                        // When it left the diver (issue #5588) and what it
                        // sold for (issue #6254): theirs alone, as what
                        // they paid is.
                        if (!omitPurchaseDetails && item.hasEndedOwnership) {
                          if (item.ownershipEndDate case final end?) {
                            builder.element(
                              'ownershipenddate',
                              nest: end.toIso8601String(),
                            );
                          }
                        }
                        if (!omitPurchaseDetails) {
                          if (item.salePrice case final price?) {
                            builder.element(
                              'saleprice',
                              nest: price.toString(),
                            );
                            builder.element(
                              'salecurrency',
                              nest: item.saleCurrency,
                            );
                          }
                        }
                        if (item.lastServiceDate != null) {
                          builder.element(
                            'lastservicedate',
                            nest: item.lastServiceDate!.toIso8601String(),
                          );
                        }
                        if (item.serviceIntervalDays != null) {
                          builder.element(
                            'serviceintervaldays',
                            nest: item.serviceIntervalDays.toString(),
                          );
                        }
                        builder.element(
                          'isactive',
                          nest: item.isActive.toString(),
                        );
                        if (item.notes.isNotEmpty) {
                          builder.element('notes', nest: item.notes);
                        }
                        // Condition phase 3a: the parent link and the
                        // check-ins ride inside the item so the importer
                        // can resolve them once equipment and dives exist.
                        if (item.parentEquipmentId case final parent?
                            when itemIds.contains(parent)) {
                          builder.element('parentref', nest: 'equip_$parent');
                        }
                        // The equipment catalogue record the item is and
                        // what the diver settled about catalogue records
                        // for it (issue #5118). Nothing else in the file
                        // can rebuild either.
                        if (item.catalogueId case final id?
                            when id.isNotEmpty) {
                          builder.element('catalogueid', nest: id);
                        }
                        if (item.catalogueAnswers.encode()
                            case final answers?) {
                          builder.element('catalogueanswers', nest: answers);
                        }
                        final mine =
                            observationsByItem[item.id] ??
                            const <EquipmentObservation>[];
                        if (mine.isNotEmpty) {
                          builder.element(
                            'observations',
                            nest: () {
                              for (final o in mine) {
                                _buildObservation(builder, o);
                              }
                            },
                          );
                        }
                        // Tags (issue #1942): a direct child of the item, so
                        // the importer never reads a check-in's <tags>,
                        // which sits inside <observations>.
                        UddfTagWriters.writeTagRefs(
                          builder,
                          equipmentTagIdsByItem[item.id] ?? const [],
                        );
                        // The item's tag identity (issue #2651), so a
                        // restore links the fills stored under it.
                        if (backup) {
                          if (_passportIdOf(item) case final passportId?) {
                            builder.element('passportid', nest: passportId);
                          }
                          // Who gear the diver does not own came from
                          // (issue #3326). It can name a person, so a file
                          // made to share leaves it out.
                          if (item.borrowedFrom case final from?) {
                            builder.element('borrowedfrom', nest: from);
                          }
                          // Who sold it to the diver (issue #5140), and who
                          // they sold it to (issue #6254), for the same
                          // reason.
                          if (item.retailer case final seller?) {
                            builder.element('seller', nest: seller);
                          }
                          if (item.buyer case final buyer?) {
                            builder.element('soldto', nest: buyer);
                          }
                          // The item's service clocks (issue #2651).
                          UddfServiceClockWriters.writeSchedules(
                            builder,
                            serviceSchedulesByItem[item.id] ?? const [],
                          );
                        }
                      },
                    );
                  }
                },
              );
            }

            // Certifications
            if (certifications != null && certifications.isNotEmpty) {
              builder.element(
                'certifications',
                nest: () {
                  for (final cert in certifications) {
                    builder.element(
                      'cert',
                      attributes: {'id': 'cert_${cert.id}'},
                      nest: () {
                        builder.element('name', nest: cert.name);
                        builder.element(
                          'agency',
                          nest: catalog.agencyExportText(cert.agency),
                        );
                        if (cert.level != null) {
                          builder.element(
                            'level',
                            nest: catalog.levelExportText(cert.level!),
                          );
                        }
                        if (cert.cardNumber != null) {
                          builder.element('cardnumber', nest: cert.cardNumber);
                        }
                        if (cert.issueDate != null) {
                          builder.element(
                            'issuedate',
                            nest: cert.issueDate!.toIso8601String(),
                          );
                        }
                        if (cert.expiryDate != null) {
                          builder.element(
                            'expirydate',
                            nest: cert.expiryDate!.toIso8601String(),
                          );
                        }
                        if (cert.instructorName != null) {
                          builder.element(
                            'instructorname',
                            nest: cert.instructorName,
                          );
                        }
                        if (cert.instructorNumber != null) {
                          builder.element(
                            'instructornumber',
                            nest: cert.instructorNumber,
                          );
                        }
                        if (cert.notes.isNotEmpty) {
                          builder.element('notes', nest: cert.notes);
                        }
                      },
                    );
                  }
                },
              );
            }

            UddfCertificationCurrency.write(builder, currency);

            if (buddies != null) {
              UddfBuddyNameSuffixes.write(builder, buddies);
            }

            // Dive Centers
            if (diveCenters != null && diveCenters.isNotEmpty) {
              builder.element(
                'divecenters',
                nest: () {
                  for (final center in diveCenters) {
                    builder.element(
                      'center',
                      attributes: {'id': 'center_${center.id}'},
                      nest: () {
                        builder.element('name', nest: center.name);
                        if (center.street != null) {
                          builder.element('street', nest: center.street);
                        }
                        if (center.city != null) {
                          builder.element('city', nest: center.city);
                        }
                        if (center.stateProvince != null) {
                          builder.element(
                            'stateprovince',
                            nest: center.stateProvince,
                          );
                        }
                        if (center.postalCode != null) {
                          builder.element(
                            'postalcode',
                            nest: center.postalCode,
                          );
                        }
                        if (center.latitude != null &&
                            center.longitude != null) {
                          builder.element(
                            'latitude',
                            nest: center.latitude.toString(),
                          );
                          builder.element(
                            'longitude',
                            nest: center.longitude.toString(),
                          );
                        }
                        if (center.country != null) {
                          builder.element('country', nest: center.country);
                        }
                        if (center.phone != null) {
                          builder.element('phone', nest: center.phone);
                        }
                        if (center.whatsapp != null) {
                          builder.element('whatsapp', nest: center.whatsapp);
                        }
                        if (center.email != null) {
                          builder.element('email', nest: center.email);
                        }
                        if (center.website != null) {
                          builder.element('website', nest: center.website);
                        }
                        if (center.affiliations.isNotEmpty) {
                          builder.element(
                            'affiliations',
                            nest: center.affiliations.join(','),
                          );
                        }
                        // The number each agency gives it (issue #5661).
                        if (center.affiliationNumbers.isNotEmpty) {
                          builder.element(
                            'affiliationnumbers',
                            nest: () {
                              for (final MapEntry(:key, :value)
                                  in center.affiliationNumbers.entries) {
                                builder.element(
                                  'number',
                                  attributes: {'agency': key},
                                  nest: value,
                                );
                              }
                            },
                          );
                        }
                        if (center.rating != null) {
                          builder.element(
                            'rating',
                            nest: center.rating.toString(),
                          );
                        }
                        if (center.notes.isNotEmpty) {
                          builder.element('notes', nest: center.notes);
                        }
                        // The daily fill hours, minutes after midnight, for
                        // the trip fill forecast; set together or not at all.
                        if ((center.fillOpensAt, center.fillClosesAt) case (
                          final int opens,
                          final int closes,
                        )) {
                          builder.element('fillopensat', nest: '$opens');
                          builder.element('fillclosesat', nest: '$closes');
                        }
                        // Out of business: without it a restored center
                        // with hours would read "Open now" (#4667).
                        if (center.isPermanentlyClosed) {
                          builder.element('permanentlyclosed', nest: 'true');
                        }
                        // Opening hours (issue #4667), as a site's are.
                        final openingHours = encodeOpeningHours(
                          center.openingHours,
                        );
                        if (openingHours != null) {
                          builder.element('openinghours', nest: openingHours);
                        }
                      },
                    );
                  }
                },
              );
            }

            // Species
            if (species != null && species.isNotEmpty) {
              builder.element(
                'species',
                nest: () {
                  for (final spec in species) {
                    builder.element(
                      'spec',
                      attributes: {'id': 'species_${spec.id}'},
                      nest: () {
                        builder.element('commonname', nest: spec.commonName);
                        if (spec.scientificName != null) {
                          builder.element(
                            'scientificname',
                            nest: spec.scientificName,
                          );
                        }
                        builder.element('category', nest: spec.category.name);
                        // Whether the entry names a group of animals rather
                        // than one species (issue #5692).
                        builder.element('isgroup', nest: '${spec.isGroup}');
                        if (spec.taxonomyClass != null) {
                          builder.element(
                            'taxonomyclass',
                            nest: spec.taxonomyClass,
                          );
                        }
                        if (spec.description != null) {
                          builder.element(
                            'description',
                            nest: spec.description,
                          );
                        }
                      },
                    );
                  }
                },
              );
            }

            // Custom service kinds (issue #2651), before anything refers
            // to them.
            UddfServiceClockWriters.writeKinds(
              builder,
              serviceKinds ?? const [],
            );

            // Service Records
            if (serviceRecords != null && serviceRecords.isNotEmpty) {
              builder.element(
                'servicerecords',
                nest: () {
                  for (final record in serviceRecords) {
                    builder.element(
                      'record',
                      attributes: {'id': 'service_${record.id}'},
                      nest: () {
                        builder.element(
                          'equipmentref',
                          nest: 'equip_${record.equipmentId}',
                        );
                        builder.element(
                          'servicecategory',
                          nest: record.serviceCategory.name,
                        );
                        if (record.serviceKindId case final kind?) {
                          builder.element('servicekind', nest: kind);
                        }
                        builder.element(
                          'servicedate',
                          nest: record.serviceDate.toIso8601String(),
                        );
                        // Wall-clock minutes after midnight (#5851).
                        if (record.serviceTimeMinutes case final minutes?) {
                          builder.element(
                            'servicetimeminutes',
                            nest: '$minutes',
                          );
                        }
                        if (record.provider != null) {
                          builder.element('provider', nest: record.provider);
                        }
                        if (record.cost != null) {
                          builder.element('cost', nest: record.cost.toString());
                          builder.element('currency', nest: record.currency);
                        }
                        if (record.nextServiceDue != null) {
                          builder.element(
                            'nextservicedue',
                            nest: record.nextServiceDue!.toIso8601String(),
                          );
                        }
                        if (record.notes.isNotEmpty) {
                          builder.element('notes', nest: record.notes);
                        }
                        // The version a firmware update installed (#5104).
                        if (record.firmwareVersion case final version?) {
                          builder.element('firmwareversion', nest: version);
                        }
                      },
                    );
                  }
                },
              );
            }

            // Cylinder fills (issue #2651)
            UddfFillWriters.writeFills(builder, fills ?? const []);

            // Settings
            if (settings != null && settings.isNotEmpty) {
              builder.element(
                'settings',
                nest: () {
                  for (final entry in settings.entries) {
                    builder.element(
                      'setting',
                      attributes: {'key': entry.key},
                      nest: entry.value,
                    );
                  }
                },
              );
            }

            // Tags (no UDDF equivalent)
            if (tags != null && tags.isNotEmpty) {
              builder.element(
                'tags',
                nest: () {
                  for (final tag in tags) {
                    builder.element(
                      'tag',
                      attributes: {'id': 'tag_${tag.id}'},
                      nest: () {
                        builder.element('name', nest: tag.name);
                        if (tag.colorHex != null) {
                          builder.element('color', nest: tag.colorHex);
                        }
                        // Where the tag is offered (issue #1765).
                        builder.element(
                          'appliestodives',
                          nest: tag.appliesTo(TagScope.dives).toString(),
                        );
                        builder.element(
                          'appliestosites',
                          nest: tag.appliesTo(TagScope.sites).toString(),
                        );
                        builder.element(
                          'appliestoequipment',
                          nest: tag.appliesTo(TagScope.equipment).toString(),
                        );
                        builder.element(
                          'appliestomedia',
                          nest: tag.appliesTo(TagScope.media).toString(),
                        );
                        builder.element(
                          'appliestodocuments',
                          nest: tag.appliesTo(TagScope.documents).toString(),
                        );
                        builder.element(
                          'appliestocenters',
                          nest: tag.appliesTo(TagScope.centers).toString(),
                        );
                        builder.element(
                          'appliestobuddies',
                          nest: tag.appliesTo(TagScope.buddies).toString(),
                        );
                      },
                    );
                  }
                },
              );
            }

            // Custom site types (issue #1765); built-ins go by slug.
            UddfSiteClassificationWriters.writeCustomSiteTypeDefinitions(
              builder,
              customSiteTypes ?? const [],
            );

            // The diver's site type to dive type mapping (issue #2026).
            UddfSiteClassificationWriters.writeSiteTypeDiveTypeLinks(
              builder,
              siteTypeDiveTypeLinks ?? const [],
            );

            // Custom Dive Types (no UDDF equivalent - UDDF has fixed types)
            if (customDiveTypes != null && customDiveTypes.isNotEmpty) {
              builder.element(
                'divetypes',
                nest: () {
                  for (final diveType in customDiveTypes) {
                    builder.element(
                      'divetype',
                      attributes: {'id': diveType.id},
                      nest: () {
                        builder.element('name', nest: diveType.name);
                        builder.element(
                          'sortorder',
                          nest: diveType.sortOrder.toString(),
                        );
                        builder.element(
                          'isbuiltin',
                          nest: diveType.isBuiltIn.toString(),
                        );
                      },
                    );
                  }
                },
              );
            }

            // Custom Dive Roles (no UDDF equivalent; #551). Ids are
            // preserved so dive_buddies.role / dives.diver_role references
            // resolve after restore.
            if (customDiveRoles != null && customDiveRoles.isNotEmpty) {
              builder.element(
                'diveroles',
                nest: () {
                  for (final diveRole in customDiveRoles) {
                    builder.element(
                      'diverole',
                      attributes: {'id': diveRole.id},
                      nest: () {
                        builder.element('name', nest: diveRole.name);
                        builder.element(
                          'sortorder',
                          nest: diveRole.sortOrder.toString(),
                        );
                        builder.element(
                          'isbuiltin',
                          nest: diveRole.isBuiltIn.toString(),
                        );
                      },
                    );
                  }
                },
              );
            }

            // Dive Computers (no UDDF equivalent)
            if (diveComputers != null && diveComputers.isNotEmpty) {
              builder.element(
                'divecomputers',
                nest: () {
                  for (final computer in diveComputers) {
                    builder.element(
                      'computer',
                      attributes: {'id': 'computer_${computer.id}'},
                      nest: () {
                        builder.element('name', nest: computer.name);
                        if (computer.manufacturer != null) {
                          builder.element(
                            'manufacturer',
                            nest: computer.manufacturer,
                          );
                        }
                        if (computer.model != null) {
                          builder.element('model', nest: computer.model);
                        }
                        if (computer.serialNumber != null) {
                          builder.element(
                            'serialnumber',
                            nest: computer.serialNumber,
                          );
                        }
                        if (computer.firmwareVersion != null) {
                          builder.element(
                            'firmwareversion',
                            nest: computer.firmwareVersion,
                          );
                        }
                        if (computer.connectionType != null) {
                          builder.element(
                            'connectiontype',
                            nest: computer.connectionType,
                          );
                        }
                        if (computer.bluetoothAddress != null) {
                          builder.element(
                            'bluetoothaddress',
                            nest: computer.bluetoothAddress,
                          );
                        }
                        builder.element(
                          'isfavorite',
                          nest: computer.isFavorite.toString(),
                        );
                        if (computer.notes.isNotEmpty) {
                          builder.element('notes', nest: computer.notes);
                        }
                      },
                    );
                  }
                },
              );
            }

            // Equipment Sets (no UDDF equivalent)
            if (equipmentSets != null && equipmentSets.isNotEmpty) {
              builder.element(
                'equipmentsets',
                nest: () {
                  for (final set in equipmentSets) {
                    builder.element(
                      'set',
                      attributes: {'id': 'set_${set.id}'},
                      nest: () {
                        builder.element('name', nest: set.name);
                        if (set.description.isNotEmpty) {
                          builder.element('description', nest: set.description);
                        }
                        if (set.equipmentIds.isNotEmpty) {
                          builder.element(
                            'items',
                            nest: () {
                              for (final itemId in set.equipmentIds) {
                                builder.element(
                                  'itemref',
                                  nest: 'equip_$itemId',
                                );
                              }
                            },
                          );
                        }
                        // The sets this one includes (issue #4525), in
                        // order. Its weight presets and cylinder
                        // configurations are not in this file, so they do
                        // not travel.
                        if (set.includedSetIds.isNotEmpty) {
                          builder.element(
                            'includes',
                            nest: () {
                              for (final setId in set.includedSetIds) {
                                builder.element('setref', nest: 'set_$setId');
                              }
                            },
                          );
                        }
                      },
                    );
                  }
                },
              );
            }

            // Assembly templates (issue #1487): one element per
            // equipment_components row, refs prefixed like every other
            // private-block reference.
            if (components != null && components.isNotEmpty) {
              builder.element(
                'components',
                nest: () {
                  for (final c in components) {
                    builder.element(
                      'component',
                      attributes: {
                        'parent': 'equip_${c.parentEquipmentId}',
                        'component': 'equip_${c.componentEquipmentId}',
                        'order': '${c.sortOrder}',
                      },
                      nest: () {
                        if (c.role.isNotEmpty) {
                          builder.element('role', nest: c.role);
                        }
                      },
                    );
                  }
                },
              );
            }

            // Gear provenance per dive: the assembly a row was attached
            // through and the set that was applied.
            if (linkDives.isNotEmpty) {
              builder.element(
                'gearlinks',
                nest: () {
                  for (final d in linkDives) {
                    builder.element(
                      'dive',
                      attributes: {'ref': 'dive_${d.id}'},
                      nest: () {
                        for (final g in d.gear) {
                          if (!_hasProvenance(g)) continue;
                          builder.element(
                            'link',
                            attributes: {
                              'item': 'equip_${g.item.id}',
                              if (g.viaEquipmentId != null)
                                'via': 'equip_${g.viaEquipmentId}',
                              if (g.viaSetId != null)
                                'set': 'set_${g.viaSetId}',
                            },
                          );
                        }
                      },
                    );
                  }
                },
              );
            }

            if (roleRows.isNotEmpty) {
              builder.element(
                'buddyroles',
                nest: () {
                  for (final entry in roleRows.entries) {
                    builder.element(
                      'dive',
                      attributes: {'ref': 'dive_${entry.key}'},
                      nest: () {
                        // One entry per role, Buddy included when it is
                        // one of several, so the set restores exactly
                        // (issue #1221).
                        for (final row in entry.value) {
                          for (final roleId in row.roleIds) {
                            builder.element(
                              'buddy',
                              attributes: {
                                'ref': 'buddy_${row.buddy.id}',
                                'role': roleId,
                              },
                            );
                          }
                        }
                      },
                    );
                  }
                },
              );
            }

            // The tissue state each dive's computer reported, which no
            // standard element holds.
            if (streamed != null) {
              streamed.writeSlot(builder, UddfStreamedSections.computerTissue);
            } else {
              UddfComputerTissue.write(
                builder,
                computerTissueDives ?? const <Dive>[],
              );
            }

            // Each band-picked dive's visibility range, which the standard
            // <visibility> element cannot hold.
            UddfVisibilityRange.write(builder, bandPickDives ?? const <Dive>[]);
            // And each band-picked swell (issue #5197), for the same reason.
            UddfSwellRange.write(builder, bandPickDives ?? const <Dive>[]);

            // Courses (no UDDF equivalent)
            if (courses != null && courses.isNotEmpty) {
              builder.element(
                'courses',
                nest: () {
                  for (final course in courses) {
                    builder.element(
                      'course',
                      attributes: {'id': 'course_${course.id}'},
                      nest: () {
                        builder.element('name', nest: course.name);
                        builder.element(
                          'agency',
                          nest: catalog.agencyExportText(course.agency),
                        );
                        if (course.startDate == null) {
                          builder.element('datesnotset', nest: 'true');
                        }
                        if (course.startDate != null) {
                          builder.element(
                            'startdate',
                            nest: course.startDate!.toIso8601String(),
                          );
                        }
                        if (course.completionDate != null) {
                          builder.element(
                            'completiondate',
                            nest: course.completionDate!.toIso8601String(),
                          );
                        }
                        if (course.instructorName != null) {
                          builder.element(
                            'instructorname',
                            nest: course.instructorName,
                          );
                        }
                        if (course.instructorNumber != null) {
                          builder.element(
                            'instructornumber',
                            nest: course.instructorNumber,
                          );
                        }
                        // Everyone who taught it (issue #5728); the single
                        // fields above keep the first Instructor for other
                        // readers and older Submersion builds.
                        if (course.instructors.isNotEmpty) {
                          builder.element(
                            'instructors',
                            nest: () {
                              for (final e in course.instructors) {
                                builder.element(
                                  'instructor',
                                  attributes: {'role': e.role.name},
                                  nest: () {
                                    if (e.name != null) {
                                      builder.element('name', nest: e.name);
                                    }
                                    if (e.number != null) {
                                      builder.element('number', nest: e.number);
                                    }
                                    if (e.buddyId != null) {
                                      builder.element(
                                        'link',
                                        attributes: {
                                          'ref': 'buddy_${e.buddyId}',
                                        },
                                      );
                                    }
                                  },
                                );
                              }
                            },
                          );
                        }
                        if (course.location != null) {
                          builder.element('location', nest: course.location);
                        }
                        // What the course cost (#5912); no currency is the
                        // diver's default.
                        if (course.cost != null) {
                          builder.element('cost', nest: course.cost.toString());
                          if (course.costCurrency != null) {
                            builder.element(
                              'currency',
                              nest: course.costCurrency,
                            );
                          }
                        }
                        if (course.notes.isNotEmpty) {
                          builder.element('notes', nest: course.notes);
                        }
                        // Links to the certifications earned, read from the
                        // certification side (#2515)
                        for (final cert in [
                          ...?certifications,
                        ].where((c) => c.courseId == course.id)) {
                          builder.element(
                            'link',
                            attributes: {'ref': 'cert_${cert.id}'},
                          );
                        }
                        // Link to instructor buddy record
                        if (course.instructorId != null) {
                          builder.element(
                            'link',
                            attributes: {'ref': 'buddy_${course.instructorId}'},
                          );
                        }
                      },
                    );
                  }
                },
              );
            }

            // Owner extended data (medical, emergency, insurance - not in UDDF standard)
            if (owner != null) {
              builder.element(
                'ownerextended',
                nest: () {
                  if (owner.medicalNotes.isNotEmpty) {
                    builder.element('medicalnotes', nest: owner.medicalNotes);
                  }
                  if (owner.bloodType != null) {
                    builder.element('bloodtype', nest: owner.bloodType);
                  }
                  if (owner.allergies != null) {
                    builder.element('allergies', nest: owner.allergies);
                  }
                  if (owner.medications != null) {
                    builder.element('medications', nest: owner.medications);
                  }
                  if (owner.medicalClearanceExpiryDate != null) {
                    builder.element(
                      'medicalclearanceexpirydate',
                      nest: owner.medicalClearanceExpiryDate!.toIso8601String(),
                    );
                  }
                  if (owner.emergencyContact.isComplete) {
                    builder.element(
                      'emergencycontact',
                      nest: () {
                        if (owner.emergencyContact.name != null) {
                          builder.element(
                            'name',
                            nest: owner.emergencyContact.name,
                          );
                        }
                        if (owner.emergencyContact.phone != null) {
                          builder.element(
                            'phone',
                            nest: owner.emergencyContact.phone,
                          );
                        }
                        if (owner.emergencyContact.relation != null) {
                          builder.element(
                            'relationship',
                            nest: owner.emergencyContact.relation,
                          );
                        }
                      },
                    );
                  }
                  if (owner.emergencyContact2.isComplete) {
                    builder.element(
                      'emergencycontact2',
                      nest: () {
                        if (owner.emergencyContact2.name != null) {
                          builder.element(
                            'name',
                            nest: owner.emergencyContact2.name,
                          );
                        }
                        if (owner.emergencyContact2.phone != null) {
                          builder.element(
                            'phone',
                            nest: owner.emergencyContact2.phone,
                          );
                        }
                        if (owner.emergencyContact2.relation != null) {
                          builder.element(
                            'relationship',
                            nest: owner.emergencyContact2.relation,
                          );
                        }
                      },
                    );
                  }
                  // Gated on any detail, not on the provider name: a policy
                  // number or an assistance line saved without naming the
                  // insurer would otherwise never reach the file.
                  if (owner.insurance.hasAnyDetail) {
                    builder.element(
                      'insurance',
                      nest: () {
                        if (owner.insurance.providerLabel != null) {
                          builder.element(
                            'provider',
                            nest: owner.insurance.providerLabel,
                          );
                        }
                        if (owner.insurance.policyLabel != null) {
                          builder.element(
                            'policynumber',
                            nest: owner.insurance.policyLabel,
                          );
                        }
                        if (owner.insurance.expiryDate != null) {
                          builder.element(
                            'expirydate',
                            nest: owner.insurance.expiryDate!.toIso8601String(),
                          );
                        }
                        if (owner.insurance.assistanceLine != null) {
                          builder.element(
                            'emergencyphone',
                            nest: owner.insurance.assistanceLine,
                          );
                        }
                        if (owner.insurance.officeLine != null) {
                          builder.element(
                            'phone',
                            nest: owner.insurance.officeLine,
                          );
                        }
                      },
                    );
                  }
                  if (owner.notes.isNotEmpty) {
                    builder.element('notes', nest: owner.notes);
                  }
                },
              );
            }

            // Trip extended data (resort/liveaboard names, trip type, and
            // the mark of a trip not dated yet - not in UDDF standard)
            if (trips != null && trips.isNotEmpty) {
              final tripsWithExtendedData = trips.where(
                (t) =>
                    (t.resortName != null && t.resortName!.isNotEmpty) ||
                    (t.liveaboardName != null &&
                        t.liveaboardName!.isNotEmpty) ||
                    t.tripType != TripType.shore ||
                    !t.hasDates ||
                    t.visibilityScalePreset != null ||
                    t.visibilityExcellentM != null ||
                    t.visibilityGoodM != null ||
                    t.visibilityModerateM != null,
              );
              if (tripsWithExtendedData.isNotEmpty) {
                builder.element(
                  'tripextended',
                  nest: () {
                    for (final trip in tripsWithExtendedData) {
                      builder.element(
                        'trip',
                        attributes: {'tripref': 'trip_${trip.id}'},
                        nest: () {
                          if (trip.resortName != null &&
                              trip.resortName!.isNotEmpty) {
                            builder.element(
                              'resortname',
                              nest: trip.resortName,
                            );
                          }
                          if (trip.liveaboardName != null &&
                              trip.liveaboardName!.isNotEmpty) {
                            builder.element(
                              'liveaboardname',
                              nest: trip.liveaboardName,
                            );
                          }
                          if (trip.tripType != TripType.shore) {
                            builder.element(
                              'triptype',
                              nest: trip.tripType.name,
                            );
                          }
                          // Deliberately undated (issue #5287), told apart
                          // from a foreign trip that simply has no dates.
                          if (!trip.hasDates) {
                            builder.element('datesnotset', nest: 'true');
                          }
                          // The trip's own visibility scale (issue #5543),
                          // and its kept Custom thresholds in metres.
                          if (trip.visibilityScalePreset case final preset?) {
                            builder.element(
                              'visibilityscale',
                              nest: preset.name,
                            );
                          }
                          for (final (name, value) in [
                            ('visibilityexcellent', trip.visibilityExcellentM),
                            ('visibilitygood', trip.visibilityGoodM),
                            ('visibilitymoderate', trip.visibilityModerateM),
                          ]) {
                            if (value != null) {
                              builder.element(name, nest: value.toString());
                            }
                          }
                        },
                      );
                    }
                  },
                );
              }
            }

            if (streamed != null) {
              for (final section in const [
                UddfStreamedSections.dataSources,
                UddfStreamedSections.tankSources,
                UddfStreamedSections.tankPressureSeries,
                UddfStreamedSections.sourceProfiles,
              ]) {
                streamed.writeSlot(builder, section);
              }
            } else {
              // Per-source provenance for the dumps in <divecomputercontrol>.
              buildDataSources(
                builder,
                dataSources ?? const [],
                dataSourceDumps,
                includeIdentity: includeSourceIdentity,
              );
              // Which of those sources recorded each tank and its pressures.
              UddfSourceAttribution.write(
                builder,
                dives: attributedDives,
                pressures: diveTankPressures,
                sources: dataSources ?? const [],
              );
            }
          },
        );
      },
    );
  }

  /// The id a `<divecomputer>` is declared under; see
  /// [UddfGearWriters.computerRefId], which owns it so the gear writers need
  /// nothing from this file. Callers must still check the id is actually
  /// declared before linking to it; see [buildDiveComputerControl].
  static String computerRefId(String model, String? serial) =>
      UddfGearWriters.computerRefId(model, serial);

  /// Hex encode, matching SQLite's `hex()` and the convention
  /// `dive_repository_impl.dart` documents for raw fingerprints.
  static String _hex(Uint8List bytes) => bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join();

  /// The Submersion per-source provenance record.
  ///
  /// One `<source>` entry per `dive_data_sources` row, carrying every column
  /// except the blob itself. This exists because UDDF has nowhere to put the
  /// libdivecomputer descriptor triple, without which a restored dump can
  /// never be re-parsed, and nowhere to put the per-source metric snapshot,
  /// since a UDDF `<dive>` carries only the consolidated values.
  ///
  /// Entries are written for rows with no bytes as well. Omitting them would
  /// restore a dive that had one plain source beside one carrying bytes with
  /// fewer sources than it had.
  ///
  /// [encodedById] is the same map [buildDiveComputerControl] writes from, and
  /// `hasdump` is derived from it rather than from the row's own bytes. The
  /// two must agree: the importer pairs the nth dump with the nth entry
  /// claiming one, so a row that claims a dump it did not get would shift
  /// every later dump onto the wrong row, descriptor triple included. A row
  /// can hold bytes and still get no dump when its encode failed.
  ///
  /// With [includeIdentity] false each entry leaves out the computer's model
  /// and serial and the source's file name and id, which name the diver's
  /// gear, and its descriptor unless the entry has a dump to re-parse: a
  /// dives export shared without gear writes the rest of the row and no more.
  /// Each recording still restores as its own source, with no computer. A
  /// dump itself still holds the computer's identity, serial included, so a
  /// share with raw data ticked carries it there.
  static void buildDataSources(
    XmlBuilder builder,
    List<DiveSourceExport> sources,
    Map<String, String?> encodedById, {
    bool includeIdentity = true,
  }) {
    if (sources.isEmpty) return;

    builder.element(
      'datasources',
      nest: () {
        for (final source in sources) {
          builder.element(
            'source',
            attributes: {
              'diveref': 'dive_${source.diveId}',
              'ordinal': '${source.ordinal}',
              'hasdump': '${encodedById[source.id] != null}',
            },
            nest: () {
              // The descriptor is what a re-parse of the dump needs; on an
              // entry with none it would only name the computer.
              if ((includeIdentity || encodedById[source.id] != null) &&
                  (source.descriptorVendor != null ||
                      source.descriptorProduct != null ||
                      source.descriptorModel != null)) {
                builder.element(
                  'descriptor',
                  attributes: {
                    if (source.descriptorVendor != null)
                      'vendor': source.descriptorVendor!,
                    if (source.descriptorProduct != null)
                      'product': source.descriptorProduct!,
                    if (source.descriptorModel != null)
                      'model': '${source.descriptorModel}',
                  },
                );
              }
              _dsText(
                builder,
                'libdivecomputerversion',
                source.libdivecomputerVersion,
              );
              // A source's own id can embed the device serial (a FIT
              // import's is garmin-<serial>-<start>), so it is identity too.
              if (includeIdentity) {
                _dsText(builder, 'sourceuuid', source.sourceUuid);
              }
              if (source.rawFingerprint != null &&
                  source.rawFingerprint!.isNotEmpty) {
                builder.element(
                  'fingerprint',
                  nest: _hex(source.rawFingerprint!),
                );
              }
              builder.element('primary', nest: '${source.isPrimary}');
              _dsNumber(builder, 'mergesourceslot', source.mergeSourceSlot);
              _dsNumber(builder, 'timeoffsetseconds', source.timeOffsetSeconds);
              if (includeIdentity) {
                _dsText(builder, 'computermodel', source.computerModel);
                _dsText(builder, 'computerserial', source.computerSerial);
              }
              _dsText(builder, 'sourceformat', source.sourceFormat);
              if (includeIdentity) {
                _dsText(builder, 'sourcefilename', source.sourceFileName);
              }
              _dsText(builder, 'sourcefileformat', source.sourceFileFormat);
              _dsDate(builder, 'importedat', source.importedAt);
              _dsDate(builder, 'createdat', source.createdAt);
              _dsDate(builder, 'lastparsedat', source.lastParsedAt);
              _dsNumber(builder, 'maxdepth', source.maxDepth);
              _dsNumber(builder, 'avgdepth', source.avgDepth);
              _dsNumber(builder, 'duration', source.duration);
              _dsNumber(builder, 'watertemp', source.waterTemp);
              _dsNumber(builder, 'entrylatitude', source.entryLatitude);
              _dsNumber(builder, 'entrylongitude', source.entryLongitude);
              _dsNumber(builder, 'exitlatitude', source.exitLatitude);
              _dsNumber(builder, 'exitlongitude', source.exitLongitude);
              _dsDate(builder, 'entrytime', source.entryTime);
              _dsDate(builder, 'exittime', source.exitTime);
              _dsNumber(builder, 'maxascentrate', source.maxAscentRate);
              _dsNumber(builder, 'maxdescentrate', source.maxDescentRate);
              _dsNumber(builder, 'surfaceinterval', source.surfaceInterval);
              _dsNumber(builder, 'cns', source.cns);
              _dsNumber(builder, 'otu', source.otu);
              _dsText(builder, 'decoalgorithm', source.decoAlgorithm);
              _dsNumber(builder, 'gradientfactorlow', source.gradientFactorLow);
              _dsNumber(
                builder,
                'gradientfactorhigh',
                source.gradientFactorHigh,
              );
            },
          );
        }
      },
    );
  }

  static void _dsText(XmlBuilder builder, String name, String? value) {
    if (value == null || value.isEmpty) return;
    builder.element(name, nest: value);
  }

  static void _dsNumber(XmlBuilder builder, String name, num? value) {
    if (value == null) return;
    builder.element(name, nest: '$value');
  }

  static void _dsDate(XmlBuilder builder, String name, DateTime? value) {
    if (value == null) return;
    builder.element(name, nest: value.toIso8601String());
  }

  /// The UDDF standard `<divecomputercontrol>` section, which the
  /// specification places last in the document.
  ///
  /// One `<divecomputerdump>` per source that has an encoded payload in
  /// [encodedById], keyed by [DiveSourceExport.id]. A source mapped to null
  /// failed to compress; its dump and nothing else is omitted, because this
  /// is a backup path and a file missing one dump beats no file at all.
  ///
  /// [declaredComputerIds] is the set of ids the document actually declared
  /// as `<divecomputer id=...>`. A computer link is written only for a source
  /// whose [computerRefId] is in that set, because every ref written here has
  /// to point at an id the standard itself declares or it dangles under IDREF
  /// validation.
  ///
  /// Two cases make this a set rather than a boolean. The dives only export
  /// declares no computers at all, so it passes an empty set. And in the full
  /// export the declarations are minted from the dives' own model and serial
  /// snapshots, so a multi-source dive's second computer is never declared
  /// even though that source row names it.
  static void buildDiveComputerControl(
    XmlBuilder builder,
    List<DiveSourceExport> sources,
    Map<String, String?> encodedById, {
    required Set<String> declaredComputerIds,
  }) {
    final withPayload = sources
        .where((s) => encodedById[s.id] != null)
        .toList(growable: false);
    if (withPayload.isEmpty) return;

    builder.element(
      'divecomputercontrol',
      nest: () {
        for (final source in withPayload) {
          builder.element(
            'divecomputerdump',
            nest: () {
              builder.element(
                'link',
                attributes: {'ref': 'dive_${source.diveId}'},
              );
              final model = source.computerModel;
              if (model != null && model.isNotEmpty) {
                final ref = computerRefId(model, source.computerSerial);
                if (declaredComputerIds.contains(ref)) {
                  builder.element('link', attributes: {'ref': ref});
                }
              }
              // The specification means "when the dump was captured", so this
              // is the source row's importedAt, not the dive's own datetime.
              // The dive link is what ties the dump back to its dive.
              builder.element(
                'datetime',
                nest: source.importedAt.toIso8601String(),
              );
              builder.element('dcdump', nest: encodedById[source.id]!);
            },
          );
        }
      },
    );
  }

  /// One `<tankdata>` per cylinder [dive] used, each with the id its
  /// samples' `<tankpressure ref>` names. Shared by the full backup and the
  /// dives-only export, which declared no cylinders before issue #1874.
  ///
  /// [includeIdentity] false leaves out what identifies the diver's own
  /// cylinder (its name and air-integration transmitter serial), for a
  /// dives-only share without gear; the dive data is written either way.
  ///
  /// [includeHandSetFields] writes the values the diver set by hand (issue
  /// #5057), for the full backup only: they say who set the values, so a
  /// file shared with other people leaves them out, as it leaves out the
  /// dive's own.
  static void writeTankData(
    XmlBuilder builder,
    Dive dive, {
    bool includeIdentity = true,
    bool includeHandSetFields = false,
  }) {
    for (final tank in dive.tanks) {
      builder.element(
        'tankdata',
        attributes: {'id': 'tank_${tank.id}'},
        nest: () {
          // Link to gas mix
          builder.element(
            'link',
            attributes: {'ref': UddfGasMixWriters.mixId(tank.gasMix)},
          );
          // Tank name
          if (includeIdentity && tank.name != null && tank.name!.isNotEmpty) {
            builder.element('tankname', nest: tank.name);
          }
          // Volume: UDDF tankvolume is CUBIC METERS per spec (#158).
          // Stored volume is liters, so divide by 1000 on the way out.
          // Re-importing is exact at any volume because the element
          // declares its unit, which switches the importer to strict m3
          // instead of the exporter-quirk plausibility ladder.
          if (tank.volume != null) {
            // The unit attribute is what makes re-import exact. It is
            // not UDDF-standard (other readers ignore it), but our own
            // exports before this change wrote LITERS into the same
            // element, and nothing else in the file distinguishes the
            // two conventions, so inferring from the Submersion marker
            // would silently scale those old files by 1000.
            builder.element(
              'tankvolume',
              attributes: {'unit': 'm3'},
              nest: (tank.volume! / 1000).toString(),
            );
          }
          // Working pressure in Pascal (UDDF standard)
          if (tank.workingPressure != null) {
            builder.element(
              'tankworkingpressure',
              nest: (tank.workingPressure! * 100000).toStringAsFixed(0),
            );
          }
          // Start pressure in Pascal
          if (tank.startPressure != null) {
            builder.element(
              'tankpressurebegin',
              nest: (tank.startPressure! * 100000).toStringAsFixed(0),
            );
          }
          // End pressure in Pascal
          if (tank.endPressure != null) {
            builder.element(
              'tankpressureend',
              nest: (tank.endPressure! * 100000).toStringAsFixed(0),
            );
          }
          // Tank role (app-specific)
          builder.element('tankrole', nest: tank.role.name);
          // Tank material
          if (tank.material != null) {
            builder.element('tankmaterial', nest: tank.material!.name);
          }
          // Tank order (for multi-tank configurations)
          builder.element('tankorder', nest: tank.order.toString());
          // Air-integration transmitter serial (app-specific): UDDF
          // has no element for it, and it is the cylinder's identity
          // across computers, so our own round trip must keep it.
          final transmitterSerial = normalizeTransmitterSerial(
            tank.transmitterSerial,
          );
          if (includeIdentity && transmitterSerial != null) {
            builder.element('transmitterserial', nest: transmitterSerial);
          }
          // The computer's index of this cylinder (app-specific): once the
          // diver removes or reorders a cylinder its order no longer says
          // which cylinder of the computer's it is, and a restore without
          // this pairs the next re-parse by order, writing the computer's
          // other cylinder over this one. Absent means "same as order".
          final sourceTankIndex = tank.sourceTankIndex;
          if (sourceTankIndex != null) {
            builder.element('sourcetankindex', nest: '$sourceTankIndex');
          }
          // The values the diver set by hand (app-specific, issue #5057):
          // without them a restored dive's next re-parse or resync would
          // overwrite those values.
          final handSetFields = tank.handSetFields;
          if (includeHandSetFields &&
              handSetFields != null &&
              handSetFields.isNotEmpty) {
            builder.element('handsetfields', nest: handSetFields);
          }
        },
      );
    }
  }

  /// The gas mix id a dive starts on, for the `<switchmix>` on its first
  /// sample: the first tank's mix. Both dive writers use it, so the two
  /// exports name the same mix.
  ///
  /// Null for a dive with no tanks, whose starting gas is unknown. Naming air
  /// there was a guess that a restore turned into a cylinder the diver never
  /// logged (issue #1878). A suit inflation bottle is never the starting
  /// gas (issue #4243).
  static String? startMixId(Dive dive) {
    final tank = dive.breathingTanks.firstOrNull;
    return tank == null ? null : UddfGasMixWriters.mixId(tank.gasMix);
  }

  /// UDDF carries visibility as a distance in meters.
  ///
  /// Dives logged from v144 export their real measurement; pre-v144 dives
  /// still export the representative midpoint of their bucket. Null when the
  /// dive has no visibility at all.
  static String? visibilityForUddf(Dive dive) {
    final meters = dive.visibilityMeters;
    // Unrounded: toStringAsFixed(1) would turn a stored 6.44 into 6.4, which
    // is precision loss on the way out and defeats a true round trip.
    if (meters != null) return meters.toString();
    final legacy = dive.visibility;
    if (legacy == null || legacy == enums.Visibility.unknown) return null;
    return _visibilityToUddf(legacy);
  }

  static String _visibilityToUddf(enums.Visibility visibility) {
    switch (visibility) {
      case enums.Visibility.excellent:
        return '30'; // meters
      case enums.Visibility.good:
        return '20';
      case enums.Visibility.moderate:
        return '10';
      case enums.Visibility.poor:
        return '5';
      case enums.Visibility.unknown:
        return '0';
    }
  }
}

/// [item]'s passport id: the curated `passport_id` attribute, or null.
String? _passportIdOf(EquipmentItem item) {
  for (final a in item.attributes) {
    if (a.isCustom || a.key != EquipmentAttrKeys.passportId) continue;
    final value = a.valueText?.trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

/// One `<observation>` under an equipment item (condition phase 3a).

void _buildObservation(XmlBuilder builder, EquipmentObservation o) {
  builder.element(
    'observation',
    attributes: {'id': 'obs_${o.id}'},
    nest: () {
      builder.element('date', nest: o.observedAt.toIso8601String());
      if (o.diveId != null) {
        builder.element('diveref', nest: 'dive_${o.diveId}');
      }
      builder.element('status', nest: o.status.dbValue);
      // Every stored name, a newer peer's included: a backup must not drop
      // tags this build merely cannot read.
      final tagNames = o.storedTagNames;
      if (tagNames.isNotEmpty) {
        builder.element(
          'tags',
          nest: () {
            for (final t in tagNames) {
              builder.element('tag', nest: t);
            }
          },
        );
      }
      if (o.note.isNotEmpty) {
        builder.element('note', nest: o.note);
      }
    },
  );
}
