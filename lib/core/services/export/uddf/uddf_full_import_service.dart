import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/uddf/uddf_buddy_name_suffixes.dart';
import 'package:submersion/core/constants/enums.dart' as enums;
import 'package:submersion/core/services/export/uddf/uddf_sighting_time.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/core/services/export/uddf/uddf_certification_currency.dart';
import 'package:submersion/core/services/export/uddf/uddf_standard_certifications.dart';
import 'package:submersion/core/services/export/uddf/uddf_buddy_roles.dart';
import 'package:submersion/core/services/export/uddf/uddf_cns_unit.dart';
import 'package:submersion/core/services/export/uddf/uddf_avelo_samples.dart';
import 'package:submersion/core/services/export/uddf/uddf_computer_tissue.dart';
import 'package:submersion/core/services/export/uddf/uddf_swell_range.dart';
import 'package:submersion/core/services/export/uddf/uddf_visibility_range.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_bases.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_custom_fields.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_durations.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_logistics.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_weather.dart';
import 'package:submersion/core/services/export/uddf/uddf_dump_codec.dart';
import 'package:submersion/core/services/export/uddf/uddf_gradient_factor.dart';
import 'package:submersion/core/services/export/uddf/uddf_fill_writers.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/core/services/export/uddf/uddf_service_clock_writers.dart';
import 'package:submersion/features/dive_types/domain/dive_type_name_key.dart';
import 'package:submersion/features/universal_import/data/services/import_site_fold.dart';
import 'package:submersion/core/services/export/uddf/uddf_normalizer.dart';
import 'package:submersion/core/services/export/uddf/uddf_operator_centers.dart';
import 'package:submersion/core/services/export/uddf/uddf_removed_cylinders.dart';
import 'package:submersion/core/services/export/uddf/uddf_sighting_amount.dart';
import 'package:submersion/core/services/export/uddf/uddf_sighting_species.dart';
import 'package:submersion/core/services/export/uddf/uddf_source_attribution.dart';
import 'package:submersion/core/services/export/uddf/uddf_reporting_tanks.dart';
import 'package:submersion/core/services/export/uddf/uddf_tank_ref_router.dart';
import 'package:submersion/core/utils/dive_rating_scale.dart';
import 'package:submersion/core/utils/off_isolate.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/dive_type_mapper.dart';

/// Handles comprehensive UDDF import including all application data.
///
/// Orchestrates parsing of all entity types (dives, sites, buddies,
/// equipment, certifications, etc.) from a full Submersion UDDF export.
/// Walks the document and parses each dive itself; the per-element parsers
/// for every other entity (sites, gas mixes, buddies, equipment and so on)
/// live in [UddfImportParsers].
class UddfFullImportService {
  UddfFullImportService({
    @visibleForTesting
    OffIsolateRunner runner = LoggerService.isolateRunKeepingLogs,
  }) : _runner = runner;

  final OffIsolateRunner _runner;

  /// Private marker `_parseFullDive` leaves on a dive whose `<link ref>`
  /// matched nothing the parser knows about, so the caller can count it and
  /// then strip it. Never reaches the payload.
  static const _unresolvedSiteRefKey = '_unresolvedSiteRef';

  /// Prefixes a `<link ref>` carries when it names something other than a
  /// dive site: every id prefix Submersion's own UDDF writers mint, except
  /// `site_`.
  ///
  /// The same `<link>` elements are walked twice: once by the pass that
  /// reads trip, dive centre, course and buddy references, and once by the
  /// chain that reads sites, buddies, deco models and dive computers. A ref
  /// the chain does not recognise is only a lost site when it could have
  /// been one, or a dive that merely belongs to a trip, or whose
  /// `<divecomputer>` block went missing, would raise a `sitesUnresolved`
  /// notice about a site it never had. A foreign file's ids carry none of
  /// these prefixes and are still counted.
  ///
  /// `uddf_site_location_test.dart` pins this list to the writers, so a new
  /// entity type the exporter starts linking fails the test rather than
  /// being mistaken for a lost site.
  @visibleForTesting
  static const nonSiteRefPrefixes = {
    'buddy_',
    'center_',
    'cert_',
    'computer_',
    'course_',
    'dc_',
    'dive_',
    'equip_',
    'gf_',
    'mix_',
    'obs_',
    'owner_',
    'service_',
    'set_',
    'sitefeature_',
    'species_',
    'tag_',
    'tank_',
    'trip_',
  };

  static bool _isNonSiteRef(String ref) =>
      nonSiteRefPrefixes.any(ref.startsWith);

  /// Whether the file's `<generator>` names an app other than Submersion.
  static bool _writtenByAnotherApp(XmlElement uddfElement) {
    final name = uddfElement
        .getElement('generator')
        ?.getElement('name')
        ?.innerText
        .trim();
    return name != null &&
        name.isNotEmpty &&
        !UddfImportParsers.writtenBySubmersion(uddfElement);
  }

  static final _logger = LoggerService.forClass(UddfFullImportService);

  /// Import ALL application data from UDDF file.
  /// Returns [UddfImportResult] with all parsed data.
  ///
  /// A file of any size runs one synchronous parse from start to finish, so a
  /// large one goes to a worker isolate rather than stalling the import
  /// wizard (#3865). A file that is not valid UDDF is an answer about the
  /// data, and comes back as the [FormatException] it would be here.
  Future<UddfImportResult> importAllDataFromUddf(String uddfContent) =>
      _parseOffIsolate(uddfContent, _runner);

  /// Minimal-scope hop to the worker isolate, kept static so the closure
  /// carries the text alone and never this instance.
  static Future<UddfImportResult> _parseOffIsolate(
    String uddfContent,
    OffIsolateRunner runner,
  ) => runOffIsolate(
    () => UddfFullImportService()._parseUddf(uddfContent),
    bytes: uddfContent.length,
    isExpected: (e) => e is FormatException,
    runner: runner,
  );

  UddfImportResult _parseUddf(String uddfContent) {
    final normalized = UddfNormalizer.normalize(uddfContent);
    final document = XmlDocument.parse(normalized);
    // Namespace handling is performed by UddfNormalizer before parsing
    final uddfElement = document.rootElement;
    if (uddfElement.name.local != 'uddf') {
      throw const FormatException(
        'Invalid UDDF file: missing uddf root element',
      );
    }

    // Parse full buddy records and owner from diver section
    final buddies = <Map<String, dynamic>>[];
    final buddyMap = <String, Map<String, dynamic>>{};
    Map<String, dynamic>? owner;
    final diverElement = uddfElement.findElements('diver').firstOrNull;
    if (diverElement != null) {
      // Parse owner (current diver)
      final ownerElement = diverElement.findElements('owner').firstOrNull;
      if (ownerElement != null) {
        owner = UddfImportParsers.parseOwner(ownerElement);
      }

      // Parse buddies (skip entries with no name — they can't be imported)
      for (final buddyElement in diverElement.findElements('buddy')) {
        final buddyData = UddfImportParsers.parseFullBuddy(buddyElement);
        if (buddyData.isNotEmpty && buddyData['name'] != null) {
          // Every card another app lists for the buddy (issue #6150).
          UddfStandardCertifications.addBuddyCards(
            buddyData,
            buddyElement,
            diver: diverElement,
          );
          final buddyId = buddyElement.getAttribute('id');
          if (buddyId != null) {
            buddyMap[buddyId] = buddyData;
          }
          buddies.add(buddyData);
        }
      }
    }

    // Parse dive sites with extended fields
    final rawSites = <Map<String, dynamic>>[];
    // Every <divesite> block is read. Only the first used to be, so a file
    // carrying a second block lost its sites and every dive linking one
    // (#2209). A <site> with no id is kept: no dive can link to it, but a
    // logbook's site list holds places never dived, and a named place is
    // worth more than the id the file forgot to give it.
    for (final divesiteElement in uddfElement.findElements('divesite')) {
      for (final siteElement in divesiteElement.findElements('site')) {
        final siteData = _parseFullSite(siteElement);
        final siteId = siteElement.getAttribute('id');
        if (siteId != null) siteData['uddfId'] = siteId;
        rawSites.add(siteData);
      }
    }
    // A `<site>` the file never named is filed under its own coordinates, so
    // the review step shows where it is rather than "Unnamed" and the
    // position survives the import (#2232). A site with neither is dropped,
    // which is all it was ever worth. Unnamed sites at one spot fold into a
    // single site first: Oceanic+ mints one per dive (#2938). Named sites
    // fold only when another app wrote the file and repeats a site on one
    // spot, as DiveMate does for every dive (#5437); Submersion's own files,
    // and files naming no generator, can hold two sites under one name.
    final folded = foldImportSites(
      rawSites,
      foldSameName: _writtenByAnotherApp(uddfElement),
      sameNameFoldMeters: sameSpotMeters,
      foldSameNameWithoutPosition: false,
    );
    final sites = folded.sites;
    final siteMap = <String, Map<String, dynamic>>{
      for (final site in sites)
        if (site['uddfId'] case final String id) id: site,
    };
    for (final alias in folded.aliases.entries) {
      siteMap[alias.key] = siteMap[alias.value]!;
    }

    // Dive centers declared the standard way, as <divebase> elements, read
    // before the dives so a dive's <link> to one resolves (#6149).
    final diveBases = UddfDiveBases.parse(
      uddfElement,
      siteAliases: folded.aliases,
    );

    // Parse trips. Submersion writes one <divetrip> per trip, carrying the
    // trip's fields directly; UDDF 3.2 and Subsurface's exporter instead wrap
    // <trip> children in a single <divetrip> container. Reading only the
    // outer element turned a whole Subsurface trip list into one nameless
    // trip, which the entity importer then skipped (#239).
    final trips = <Map<String, dynamic>>[];
    final tripMap = <String, Map<String, dynamic>>{};
    for (final diveTripElement in uddfElement.findElements('divetrip')) {
      final nestedTrips = diveTripElement.findElements('trip').toList();
      final tripElements = nestedTrips.isEmpty
          ? [diveTripElement]
          : nestedTrips;
      for (final tripElement in tripElements) {
        final tripData = UddfImportParsers.parseTrip(tripElement);
        // Subsurface writes an empty <divetrip/> even when the logbook has no
        // trips at all. Carrying that through as a nameless trip made the
        // import preview offer a trip the entity importer then skipped.
        final tripName = tripData['name'] as String?;
        if (tripName == null || tripName.isEmpty) continue;
        final tripId = tripElement.getAttribute('id');
        if (tripId != null) {
          tripData['uddfId'] = tripId;
          tripMap[tripId] = tripData;
        }
        trips.add(tripData);
      }
    }

    // Parse gas definitions
    final gasMixes = <String, GasMix>{};
    final gasDefsElement = uddfElement
        .findElements('gasdefinitions')
        .firstOrNull;
    if (gasDefsElement != null) {
      for (final mixElement in gasDefsElement.findElements('mix')) {
        final mixId = mixElement.getAttribute('id');
        if (mixId != null) {
          gasMixes[mixId] = UddfImportParsers.parseGasMix(mixElement);
        }
      }
    }

    // Parse deco models for gradient factors
    final decoModels = <String, Map<String, int>>{};
    final decoModelElement = uddfElement.findElements('decomodel').firstOrNull;
    if (decoModelElement != null) {
      for (final buehlmannElement in decoModelElement.findElements(
        'buehlmann',
      )) {
        final modelId = buehlmannElement.getAttribute('id');
        if (modelId != null) {
          final gfLowText = UddfImportParsers.getElementText(
            buehlmannElement,
            'gradientfactorlow',
          );
          final gfHighText = UddfImportParsers.getElementText(
            buehlmannElement,
            'gradientfactorhigh',
          );
          decoModels[modelId] = {
            'gfLow': gfLowText != null
                ? UddfImportParsers.parseUddfInt(gfLowText) ?? 0
                : 0,
            'gfHigh': gfHighText != null
                ? UddfImportParsers.parseUddfInt(gfHighText) ?? 0
                : 0,
          };
        }
      }
    }

    // Parse dive computers from diver/owner/equipment section
    final diveComputersMap = <String, Map<String, String>>{};
    if (diverElement != null) {
      final ownerElement = diverElement.findElements('owner').firstOrNull;
      if (ownerElement != null) {
        final equipmentElement = ownerElement
            .findElements('equipment')
            .firstOrNull;
        if (equipmentElement != null) {
          for (final computerElement in equipmentElement.findElements(
            'divecomputer',
          )) {
            final computerId = computerElement.getAttribute('id');
            if (computerId != null) {
              final model = UddfImportParsers.getElementText(
                computerElement,
                'model',
              );
              final serial = UddfImportParsers.getElementText(
                computerElement,
                'serialnumber',
              );
              final firmware = UddfImportParsers.getElementText(
                computerElement,
                'firmwareversion',
              );
              diveComputersMap[computerId] = {
                'model': model ?? '',
                'serial': serial ?? '',
                'firmware': firmware ?? '',
                'manufacturer':
                    UddfImportParsers.getManufacturerName(computerElement) ??
                    '',
              };
            }
          }
        }
      }
    }

    // Parse dives with extended fields
    final dives = <Map<String, dynamic>>[];
    // The file's waypoint <cns> unit, settled once for every dive (#5216).
    final cnsPercentPerUnit = uddfCnsPercentPerUnit(document);
    final sightings = <Map<String, dynamic>>[];
    // Dives that pointed at a site the file never described (#2209).
    var divesMissingSite = 0;
    final profileDataElement = uddfElement
        .findElements('profiledata')
        .firstOrNull;
    if (profileDataElement != null) {
      for (final repGroup in profileDataElement.findElements(
        'repetitiongroup',
      )) {
        for (final diveElement in repGroup.findElements('dive')) {
          final diveData = _parseFullDive(
            diveElement,
            siteMap,
            buddyMap,
            gasMixes,
            decoModels,
            diveComputersMap,
            diveBases,
            cnsPercentPerUnit: cnsPercentPerUnit,
          );
          if (diveData.isNotEmpty) {
            if (diveData.remove(_unresolvedSiteRefKey) == true) {
              divesMissingSite++;
            }
            // An operator this does not settle on a base is linked by
            // UddfOperatorCenters below.
            if (diveData['diveCenterRef'] == null) {
              final base = diveBases.inferredFor(
                diveElement,
                operator: diveData['diveOperator'] as String?,
              );
              if (base != null) diveData['diveCenterRef'] = base;
            }
            dives.add(diveData);
            // Extract sightings from dive
            if (diveData.containsKey('sightings')) {
              final diveSightings =
                  diveData['sightings'] as List<Map<String, dynamic>>?;
              if (diveSightings != null) {
                for (final sighting in diveSightings) {
                  sighting['diveId'] =
                      diveData['id'] ?? diveElement.getAttribute('id');
                  sightings.add(sighting);
                }
              }
            }
          }
        }
      }
    }

    // Parse applicationdata section
    final equipment = <Map<String, dynamic>>[];
    final certifications = <Map<String, dynamic>>[];
    UddfCurrencyRows currency = (rules: [], prefs: [], events: []);
    final diveCenters = <Map<String, dynamic>>[];
    final species = <Map<String, dynamic>>[];
    final serviceRecords = <Map<String, dynamic>>[];
    var fills = const <Map<String, dynamic>>[];
    var serviceKinds = const <Map<String, dynamic>>[];
    final settings = <String, String>{};
    final tags = <Map<String, dynamic>>[];
    final customDiveTypes = <Map<String, dynamic>>[];
    final customSiteTypes = <Map<String, dynamic>>[];
    final siteTypeDiveTypes = <Map<String, dynamic>>[];
    final customDiveRoles = <Map<String, dynamic>>[];
    final diveComputers = <Map<String, dynamic>>[];
    final equipmentSets = <Map<String, dynamic>>[];
    final courses = <Map<String, dynamic>>[];

    // Standard UDDF location: <diver><owner><equipment> with child elements
    // like <variouspieces>, <suit>, <divecomputer>, <regulator>, <bcd>, etc.
    // MacDive and other UDDF-compliant exporters use this location rather
    // than the Submersion-private <applicationdata><submersion><equipment>.
    _collectStandardEquipment(uddfElement, equipment);

    // Standard UDDF location: <diver><owner><education><certification>
    // (issue #6150). A Submersion <certifications> block replaces these.
    certifications.addAll(UddfStandardCertifications.ofOwner(uddfElement));

    final appDataElement = uddfElement
        .findElements('applicationdata')
        .firstOrNull;
    if (appDataElement != null) {
      final submersionElement = appDataElement
          .findElements('submersion')
          .firstOrNull;
      if (submersionElement != null) {
        // Parse equipment from the Submersion-private extension path.
        // Dedup against items already extracted from the standard location.
        final existingGearUuids = <String>{
          for (final e in equipment)
            if (e['sourceUuid'] is String) e['sourceUuid'] as String,
        };
        final equipmentSection = submersionElement
            .findElements('equipment')
            .firstOrNull;
        if (equipmentSection != null) {
          for (final itemElement in equipmentSection.findElements('item')) {
            final itemData = UddfImportParsers.parseEquipmentItem(itemElement);
            if (itemData.isEmpty) continue;
            final uddfId = itemData['uddfId'];
            if (uddfId is String && existingGearUuids.contains(uddfId)) {
              continue;
            }
            equipment.add(itemData);
            if (uddfId is String) existingGearUuids.add(uddfId);
          }
        }

        // Parse certifications
        final certsSection = submersionElement
            .findElements('certifications')
            .firstOrNull;
        if (certsSection != null) {
          // A backup's own block is the full record of its cards, so it
          // replaces any standard-location copies.
          certifications.clear();
          for (final certElement in certsSection.findElements('cert')) {
            final certData = UddfImportParsers.parseCertification(certElement);
            if (certData.isNotEmpty) {
              certifications.add(certData);
            }
          }
        }

        // Certification currency (issue #2267)
        currency = UddfCertificationCurrency.parse(submersionElement);

        // Buddy name suffixes (issue #5795), onto the buddies they name.
        for (final MapEntry(key: ref, value: suffix)
            in UddfBuddyNameSuffixes.parse(submersionElement).entries) {
          buddyMap[ref]?['nameSuffix'] = suffix;
        }

        // Parse dive centers
        final centersSection = submersionElement
            .findElements('divecenters')
            .firstOrNull;
        if (centersSection != null) {
          for (final centerElement in centersSection.findElements('center')) {
            final centerData = UddfImportParsers.parseDiveCenter(centerElement);
            if (centerData.isNotEmpty) {
              diveCenters.add(centerData);
            }
          }
        }

        // Parse species
        final speciesSection = submersionElement
            .findElements('species')
            .firstOrNull;
        if (speciesSection != null) {
          for (final specElement in speciesSection.findElements('spec')) {
            final specData = UddfImportParsers.parseSpecies(specElement);
            if (specData.isNotEmpty) {
              species.add(specData);
            }
          }
        }

        // Parse service records
        final serviceSection = submersionElement
            .findElements('servicerecords')
            .firstOrNull;
        if (serviceSection != null) {
          for (final recordElement in serviceSection.findElements('record')) {
            final recordData = UddfImportParsers.parseServiceRecord(
              recordElement,
            );
            if (recordData.isNotEmpty) {
              serviceRecords.add(recordData);
            }
          }
        }

        // Cylinder fills (issue #2651)
        fills = UddfFillWriters.parseFills(submersionElement);

        // Custom service kinds (issue #2651)
        serviceKinds = UddfServiceClockWriters.parseKinds(submersionElement);

        // Parse settings
        final settingsSection = submersionElement
            .findElements('settings')
            .firstOrNull;
        if (settingsSection != null) {
          for (final settingElement in settingsSection.findElements(
            'setting',
          )) {
            final key = settingElement.getAttribute('key');
            final value = settingElement.innerText.trim();
            if (key != null && value.isNotEmpty) {
              settings[key] = value;
            }
          }
        }

        // Parse tags
        final tagsSection = submersionElement.findElements('tags').firstOrNull;
        if (tagsSection != null) {
          for (final tagElement in tagsSection.findElements('tag')) {
            final tagData = UddfImportParsers.parseTag(tagElement);
            if (tagData.isNotEmpty) {
              tags.add(tagData);
            }
          }
        }

        // Parse custom dive types
        final diveTypesSection = submersionElement
            .findElements('divetypes')
            .firstOrNull;
        if (diveTypesSection != null) {
          for (final typeElement in diveTypesSection.findElements('divetype')) {
            final typeData = UddfImportParsers.parseDiveTypeElement(
              typeElement,
            );
            if (typeData.isNotEmpty) {
              customDiveTypes.add(typeData);
            }
          }
        }

        // Parse custom site types (issue #1765)
        final siteTypesSection = submersionElement
            .findElements('sitetypes')
            .firstOrNull;
        if (siteTypesSection != null) {
          for (final typeElement in siteTypesSection.findElements('sitetype')) {
            final typeData = UddfImportParsers.parseSiteTypeElement(
              typeElement,
            );
            if (typeData.isNotEmpty) {
              customSiteTypes.add(typeData);
            }
          }
        }

        // The site type to dive type mapping (issue #2026).
        for (final link
            in submersionElement
                .findElements('sitetypedivetypes')
                .expand((section) => section.findElements('link'))) {
          final siteTypeId = link.getAttribute('sitetype')?.trim();
          final diveTypeId = link.getAttribute('divetype')?.trim();
          if (siteTypeId == null || siteTypeId.isEmpty) continue;
          if (diveTypeId == null || diveTypeId.isEmpty) continue;
          siteTypeDiveTypes.add({
            'siteTypeId': siteTypeId,
            'diveTypeId': diveTypeId,
            'linked': link.getAttribute('linked') != 'false',
          });
        }

        // Parse custom dive roles (#551)
        final diveRolesSection = submersionElement
            .findElements('diveroles')
            .firstOrNull;
        if (diveRolesSection != null) {
          for (final roleElement in diveRolesSection.findElements('diverole')) {
            final roleData = UddfImportParsers.parseDiveRoleElement(
              roleElement,
            );
            if (roleData.isNotEmpty) {
              customDiveRoles.add(roleData);
            }
          }
        }

        // Parse dive computers
        final computersSection = submersionElement
            .findElements('divecomputers')
            .firstOrNull;
        if (computersSection != null) {
          for (final computerElement in computersSection.findElements(
            'computer',
          )) {
            final computerData = UddfImportParsers.parseDiveComputer(
              computerElement,
            );
            if (computerData.isNotEmpty) {
              diveComputers.add(computerData);
            }
          }
        }

        // Parse equipment sets
        final setsSection = submersionElement
            .findElements('equipmentsets')
            .firstOrNull;
        if (setsSection != null) {
          for (final setElement in setsSection.findElements('set')) {
            final setData = UddfImportParsers.parseEquipmentSet(setElement);
            if (setData.isNotEmpty) {
              equipmentSets.add(setData);
            }
          }
        }

        // Assembly templates (issue #1487) ride on the parent item's map
        // as `components`, so the wizard's flattening keeps them. A row
        // whose parent is not on file, or with a blank end, is dropped.
        final componentsSection = submersionElement
            .findElements('components')
            .firstOrNull;
        if (componentsSection != null) {
          final byParent = <String, List<Map<String, dynamic>>>{};
          for (final element in componentsSection.findElements('component')) {
            final data = UddfImportParsers.parseComponent(element);
            final parentRef = data['parentRef'] as String;
            final componentRef = data['componentRef'] as String;
            if (parentRef.isEmpty || componentRef.isEmpty) continue;
            byParent.putIfAbsent(parentRef, () => []).add({
              'componentRef': componentRef,
              'role': data['role'],
              'sortOrder': data['sortOrder'],
            });
          }
          for (final item in equipment) {
            final parts = byParent[item['uddfId']];
            if (parts != null) item['components'] = parts;
          }
        }

        // Gear provenance per dive rides on the dive's map as `gearLinks`,
        // matched through the <dive id> already captured as sourceUuid.
        final gearLinksSection = submersionElement
            .findElements('gearlinks')
            .firstOrNull;
        if (gearLinksSection != null) {
          final byDive = UddfImportParsers.parseGearLinks(gearLinksSection);
          for (final dive in dives) {
            final links = byDive[dive['sourceUuid']];
            if (links != null && links.isNotEmpty) dive['gearLinks'] = links;
          }
        }

        // Exact per-dive roles (issue #1737), matched the same way. Parsed
        // after <diveroles>, so a custom role the file declares is known.
        final buddyRolesSection = submersionElement
            .findElements('buddyroles')
            .firstOrNull;
        if (buddyRolesSection != null) {
          final byDive = UddfBuddyRoles.parse(buddyRolesSection);
          final declaredRoleIds = {
            for (final role in customDiveRoles)
              if (role['id'] is String) role['id'] as String,
          };
          for (final dive in dives) {
            final rows = byDive[dive['sourceUuid']];
            if (rows == null || rows.isEmpty) continue;
            UddfBuddyRoles.applyExactRoles(
              dive,
              rows,
              declaredBuddies: buddyMap.keys.toSet(),
              declaredRoleIds: declaredRoleIds,
            );
          }
        }

        // The tissue state each dive's computer reported (issue #2557),
        // matched the same way.
        final computerTissueSection = submersionElement
            .findElements(UddfComputerTissue.sectionName)
            .firstOrNull;
        if (computerTissueSection != null) {
          final byDive = UddfComputerTissue.parse(computerTissueSection);
          for (final dive in dives) {
            final data = byDive[dive['sourceUuid']];
            if (data != null) UddfComputerTissue.apply(dive, data);
          }
          // The Avelo samples that ride in the same block (issue #4664).
          final aveloByDive = UddfAveloSamples.parse(computerTissueSection);
          for (final dive in dives) {
            final data = aveloByDive[dive['sourceUuid']];
            if (data != null) UddfAveloSamples.apply(dive, data);
          }
        }

        // Each dive's visibility range (issue #3226), matched the same way.
        final visibilityRangeSection = submersionElement
            .findElements(UddfVisibilityRange.sectionName)
            .firstOrNull;
        if (visibilityRangeSection != null) {
          final byDive = UddfVisibilityRange.parse(visibilityRangeSection);
          for (final dive in dives) {
            final range = byDive[dive['sourceUuid']];
            if (range != null) UddfVisibilityRange.apply(dive, range);
          }
        }

        // Each dive's swell band pick (issue #5197), matched the same way.
        final swellRangeSection = submersionElement
            .findElements(UddfSwellRange.sectionName)
            .firstOrNull;
        if (swellRangeSection != null) {
          final byDive = UddfSwellRange.parse(swellRangeSection);
          for (final dive in dives) {
            final range = byDive[dive['sourceUuid']];
            if (range != null) UddfSwellRange.apply(dive, range);
          }
        }

        // Parse courses
        final coursesSection = submersionElement
            .findElements('courses')
            .firstOrNull;
        if (coursesSection != null) {
          for (final courseElement in coursesSection.findElements('course')) {
            final courseData = UddfImportParsers.parseCourse(courseElement);
            if (courseData.isNotEmpty) {
              courses.add(courseData);
            }
          }
        }

        // Parse owner extended data (medical, emergency, insurance)
        final ownerExtSection = submersionElement
            .findElements('ownerextended')
            .firstOrNull;
        if (ownerExtSection != null && owner != null) {
          UddfImportParsers.parseOwnerExtended(ownerExtSection, owner);
        }

        // Parse trip extended data (resort/liveaboard names)
        final tripExtSection = submersionElement
            .findElements('tripextended')
            .firstOrNull;
        if (tripExtSection != null) {
          for (final tripExtElement in tripExtSection.findElements('trip')) {
            final tripRef = tripExtElement.getAttribute('tripref');
            if (tripRef != null && tripMap.containsKey(tripRef)) {
              UddfImportParsers.parseTripExtended(
                tripExtElement,
                tripMap[tripRef]!,
              );
            }
          }
        }
      }
    }

    // Every source of role links has now been read, so each person can be
    // left holding exactly one role per dive.
    for (final dive in dives) {
      UddfBuddyRoles.settle(dive, buddyMap);
    }

    _applyTripDateRanges(trips, dives);

    final sources = _parseDataSources(uddfElement);

    // Each dive's <source> entries also ride on its own map as `dataSources`,
    // like `gearLinks` above. The import wizard flattens this result into
    // entity lists and rebuilds it without dataSourcesByDiveRef, so a restore
    // through it otherwise saw no sources at all: no restored source rows,
    // and no GPS for a backup that kept it only there (#1735).
    for (final dive in dives) {
      final entries = UddfImportResult.sourcesForDive(
        sources.byDiveRef,
        dive['sourceUuid'] as String?,
      );
      if (entries.isNotEmpty) dive['dataSources'] = entries;
    }

    // Which source recorded each tank, each tank pressure series (issue
    // #2492) and each depth series (issue #3965), on the dive's own map for
    // the same reason.
    for (final (key, byDiveRef) in [
      (
        UddfSourceAttribution.tanksKey,
        UddfSourceAttribution.parseTanks(uddfElement),
      ),
      (
        UddfSourceAttribution.seriesKey,
        UddfSourceAttribution.parseSeries(uddfElement),
      ),
      (
        UddfSourceAttribution.profilesKey,
        UddfSourceAttribution.parseProfiles(uddfElement),
      ),
    ]) {
      if (byDiveRef.isEmpty) continue;
      for (final dive in dives) {
        final rows = UddfImportResult.sourcesForDive(
          byDiveRef,
          dive['sourceUuid'] as String?,
        );
        if (rows.isNotEmpty) dive[key] = rows;
      }
    }

    _harvestCustomDiveTypes(dives, customDiveTypes);
    // After the Submersion block, whose record of a center wins, and before
    // the operator harvest, so an operator naming a base links to it.
    diveBases.mergeInto(diveCenters);
    UddfOperatorCenters.harvest(dives, diveCenters);
    UddfSightingSpecies.resolve(dives, species);

    return UddfImportResult(
      dataSourcesByDiveRef: sources.byDiveRef,
      unpairedDumps: sources.unpaired,
      divesMissingSite: divesMissingSite,
      dives: dives,
      sites: sites,
      equipment: equipment,
      buddies: buddies,
      certifications: certifications,
      diveCenters: diveCenters,
      species: species,
      sightings: sightings,
      serviceRecords: serviceRecords,
      fills: fills,
      serviceKinds: serviceKinds,
      settings: settings,
      owner: owner,
      trips: trips,
      tags: tags,
      customDiveTypes: customDiveTypes,
      customSiteTypes: customSiteTypes,
      siteTypeDiveTypes: siteTypeDiveTypes,
      customDiveRoles: customDiveRoles,
      diveComputers: diveComputers,
      equipmentSets: equipmentSets,
      courses: courses,
      currencyRules: currency.rules,
      currencyPrefs: currency.prefs,
      currencyEvents: currency.events,
    );
  }

  /// Parse `<applicationdata><submersion><datasources>` and
  /// `<divecomputercontrol>`, joining them on (diveref, ordinal).
  ///
  /// Two passes rather than one: the standard section carries the bytes and
  /// the Submersion section carries everything the standard cannot express,
  /// most importantly the libdivecomputer descriptor triple. Without that
  /// triple a restored blob can never be re-parsed, because
  /// a batch re-parse (`ReparseBatchService.run`) fails any source missing
  /// it.
  ///
  /// A dump with no matching entry still yields its bytes, as a lone primary
  /// source with a null descriptor: bytes from someone else's file are not
  /// ours to discard, and re-parse already reports a source it cannot parse.
  ({Map<String, List<Map<String, dynamic>>> byDiveRef, int unpaired})
  _parseDataSources(XmlElement uddfElement) {
    final entries = <String, List<Map<String, dynamic>>>{};

    for (final appData in uddfElement.findElements('applicationdata')) {
      for (final submersion in appData.findElements('submersion')) {
        for (final block in submersion.findElements('datasources')) {
          for (final source in block.findElements('source')) {
            final diveRef = source.getAttribute('diveref');
            if (diveRef == null || diveRef.isEmpty) continue;
            entries
                .putIfAbsent(diveRef, () => <Map<String, dynamic>>[])
                .add(_parseSourceEntry(source));
          }
        }
      }
    }

    for (final list in entries.values) {
      list.sort((a, b) => (a['ordinal'] as int).compareTo(b['ordinal'] as int));
    }

    // The dump-carrying entries of each dive, in order, computed once. The
    // pairing below indexes into these, and building them per dump would
    // allocate a list for every <divecomputerdump> in the file.
    //
    // Entries appended below (a dump with no record beside it) are absent
    // from these lists on purpose: a later dump for the same dive has already
    // advanced past the claimant count, so it appends too, exactly as it
    // would have when this was rebuilt each time.
    final claimantsByRef = <String, List<Map<String, dynamic>>>{
      for (final entry in entries.entries)
        entry.key: entry.value
            .where((e) => e['hasDump'] == true)
            .toList(growable: false),
    };

    // Every dive id this document declares, so a dump's links can be matched
    // against real dives rather than guessed at by shape.
    final declaredDiveRefs = <String>{
      ...entries.keys,
      for (final profileData in uddfElement.findElements('profiledata'))
        for (final group in profileData.findElements('repetitiongroup'))
          for (final dive in group.findElements('dive'))
            ?dive.getAttribute('id'),
    };

    var unpaired = 0;
    final nextOrdinal = <String, int>{};

    for (final control in uddfElement.findElements('divecomputercontrol')) {
      for (final dump in control.findElements('divecomputerdump')) {
        final diveRef = _resolveDumpDiveRef(dump, declaredDiveRefs);
        if (diveRef == null) {
          // Nothing to attribute it to, and no dive's counter to advance.
          unpaired++;
          continue;
        }

        // Dumps are written in the same order as the entries that have them,
        // so the nth dump for a dive belongs to its nth dump-carrying entry.
        //
        // Advanced for EVERY dump carrying a resolvable dive ref, before the
        // payload is even looked at. A dump that is empty or fails to decode
        // still occupies its slot: skipping the increment would hand its
        // claimant to the NEXT readable dump, restoring one source's bytes
        // under another's descriptor triple. Decode failures are not
        // hypothetical, since the codec verifies bzip2's CRCs.
        final ordinal = nextOrdinal.update(
          diveRef,
          (v) => v + 1,
          ifAbsent: () => 0,
        );

        final text = dump.findElements('dcdump').firstOrNull?.innerText;
        if (text == null || text.trim().isEmpty) {
          unpaired++;
          continue;
        }

        final Uint8List bytes;
        try {
          bytes = UddfDumpCodec.decodeOne(text);
        } catch (e) {
          // Untrusted input: a decompression bomb, a truncated stream, a CRC
          // mismatch, or something that is not bzip2 at all. Count it and
          // keep importing; its claimant simply restores without bytes.
          _logger.warning('Skipping unreadable <dcdump> for $diveRef: $e');
          unpaired++;
          continue;
        }

        final claimants =
            claimantsByRef[diveRef] ?? const <Map<String, dynamic>>[];

        if (ordinal < claimants.length) {
          claimants[ordinal]['rawData'] = bytes;
        } else {
          // A spec-shaped dump from another application, with no Submersion
          // record beside it. Keep the bytes as a bare primary source.
          final list = entries.putIfAbsent(
            diveRef,
            () => <Map<String, dynamic>>[],
          );
          list.add({
            'ordinal': list.length,
            'hasDump': true,
            'rawData': bytes,
            'isPrimary': list.isEmpty,
          });
        }
      }
    }

    return (byDiveRef: entries, unpaired: unpaired);
  }

  /// Creates a custom dive type for every id in [dives] that is neither a
  /// built-in nor already declared in the file (#2203).
  ///
  /// [_parseDiveType] preserves a type it does not recognise as its slug
  /// rather than recording it as 'recreational'. Only Submersion's own export
  /// carries a `<submersion><divetypes>` block, so without this a third-party
  /// file's "Cenote" would leave a `dive_dive_types` row pointing at no
  /// `dive_types` row: the dive would still show the name, but the type would
  /// be missing from the picker and from filters, and editing the dive would
  /// drop it.
  static void _harvestCustomDiveTypes(
    List<Map<String, dynamic>> dives,
    List<Map<String, dynamic>> customDiveTypes,
  ) {
    final declared = {
      for (final t in customDiveTypes)
        if (t['id'] is String) t['id'] as String,
    };

    for (final dive in dives) {
      final ids = dive['diveTypeIds'];
      if (ids is! List) continue;
      final names = dive['diveTypeNames'];
      String? nameOf(String id) {
        final n = names is Map ? names[id] : null;
        return n is String ? n : null;
      }

      // Relink an id the free-text mapper mangled. Submersion's own export
      // writes `dive.diveTypeIds` into `<divetype>`, so the element text is
      // a stored id, and `generateSlug` strips the underscores out of one:
      // 'search_recovery_1a2b3c4d' would arrive as
      // 'searchrecovery1a2b3c4d', no longer matching the type the file
      // declares. Where the original text is a declared id, that is the id.
      for (var i = 0; i < ids.length; i++) {
        final id = ids[i];
        if (id is! String) continue;
        final original = nameOf(id)?.trim();
        if (original != null && original != id && declared.contains(original)) {
          ids[i] = original;
          if (names is Map) {
            names.remove(id);
            names[original] = original;
          }
        }
      }

      for (final id in ids.whereType<String>()) {
        if (kBuiltInDiveTypeIds.contains(id) || !declared.add(id)) continue;
        final name = nameOf(id);
        // A dives-only export writes the id alone, and one made from a name
        // in another script spells that name (#6232).
        final named =
            name != null && name.isNotEmpty && diveTypeNameOfKey(name) == null;
        customDiveTypes.add({
          'id': id,
          'name': named ? name : Dive.diveTypeDisplayName(id),
          if (!named) 'nameFromId': true,
          'isBuiltIn': false,
        });
      }
    }
  }

  /// One `<source>` element as a map keyed by `dive_data_sources` field name.
  Map<String, dynamic> _parseSourceEntry(XmlElement source) {
    String? text(String name) {
      final value = UddfImportParsers.getElementText(source, name);
      return (value == null || value.isEmpty) ? null : value;
    }

    int? integer(String name) {
      final value = text(name);
      return value == null ? null : int.tryParse(value);
    }

    double? decimal(String name) {
      final value = text(name);
      return value == null ? null : double.tryParse(value);
    }

    DateTime? date(String name) {
      final value = text(name);
      return value == null ? null : DateTime.tryParse(value);
    }

    final descriptor = source.findElements('descriptor').firstOrNull;
    final modelAttr = descriptor?.getAttribute('model');

    return <String, dynamic>{
      'ordinal': int.tryParse(source.getAttribute('ordinal') ?? '') ?? 0,
      'hasDump': _parseUddfBool(source.getAttribute('hasdump')),
      'rawData': null,
      'isPrimary': _parseUddfBool(text('primary')),
      'descriptorVendor': descriptor?.getAttribute('vendor'),
      'descriptorProduct': descriptor?.getAttribute('product'),
      'descriptorModel': modelAttr == null ? null : int.tryParse(modelAttr),
      'libdivecomputerVersion': text('libdivecomputerversion'),
      'sourceUuid': text('sourceuuid'),
      'rawFingerprint': _decodeHex(text('fingerprint')),
      'mergeSourceSlot': integer('mergesourceslot'),
      'timeOffsetSeconds': integer('timeoffsetseconds'),
      'computerModel': text('computermodel'),
      'computerSerial': text('computerserial'),
      'sourceFormat': text('sourceformat'),
      'sourceFileName': text('sourcefilename'),
      'sourceFileFormat': text('sourcefileformat'),
      'importedAt': date('importedat'),
      'createdAt': date('createdat'),
      'lastParsedAt': date('lastparsedat'),
      'maxDepth': decimal('maxdepth'),
      'avgDepth': decimal('avgdepth'),
      'duration': integer('duration'),
      'waterTemp': decimal('watertemp'),
      'entryLatitude': decimal('entrylatitude'),
      'entryLongitude': decimal('entrylongitude'),
      'exitLatitude': decimal('exitlatitude'),
      'exitLongitude': decimal('exitlongitude'),
      'entryTime': date('entrytime'),
      'exitTime': date('exittime'),
      'maxAscentRate': decimal('maxascentrate'),
      'maxDescentRate': decimal('maxdescentrate'),
      'surfaceInterval': integer('surfaceinterval'),
      'cns': decimal('cns'),
      'otu': decimal('otu'),
      'decoAlgorithm': text('decoalgorithm'),
      'gradientFactorLow': integer('gradientfactorlow'),
      'gradientFactorHigh': integer('gradientfactorhigh'),
    };
  }

  /// Which dive a `<divecomputerdump>` belongs to, or null if it names none.
  ///
  /// A dump may carry several `<link>` elements: Submersion's own writes the
  /// dive and, when the document declares it, the computer. So the ref cannot
  /// simply be the first one, or a dump whose dive link is missing would be
  /// filed under a computer id that no dive will ever resolve to.
  ///
  /// Nor can it require the `dive_` prefix. That is Submersion's own id shape;
  /// UDDF dive ids are arbitrary, and the restore side already accepts both
  /// shapes. Requiring the prefix silently dropped another application's
  /// dumps, whose bytes are not ours to discard.
  ///
  /// So a link is matched against the dives the document actually declares, in
  /// either shape, and only then falls back to the prefix for a file that
  /// declares no dives to match. A dump naming nothing recognisable is
  /// reported as unpaired rather than filed under a guess.
  static String? _resolveDumpDiveRef(
    XmlElement dump,
    Set<String> declaredDiveRefs,
  ) {
    final refs = dump
        .findElements('link')
        .map((link) => link.getAttribute('ref'))
        .whereType<String>()
        .where((ref) => ref.isNotEmpty)
        .toList(growable: false);

    for (final ref in refs) {
      if (declaredDiveRefs.contains(ref)) return ref;
      if (declaredDiveRefs.contains('dive_$ref')) return 'dive_$ref';
    }
    for (final ref in refs) {
      if (ref.startsWith('dive_')) return ref;
    }
    return null;
  }

  /// A UDDF boolean, read leniently.
  ///
  /// Case-insensitive, matching how every other boolean flag in this file is
  /// read, and accepting the `1` and `0` that `xs:boolean` also permits. Our
  /// own exports only ever write lowercase `true`/`false`, so this matters for
  /// hand-edited files and other applications' output.
  ///
  /// Getting it wrong is not cosmetic: a `hasdump` of `TRUE` would read as
  /// false, drop that entry from the dump claimants, and let a dump pair with
  /// the wrong source or be restored as a bare one.
  static bool _parseUddfBool(String? value) {
    final normalized = value?.trim().toLowerCase();
    return normalized == 'true' || normalized == '1';
  }

  /// Decode the hex a `<fingerprint>` carries, matching SQLite's `hex()`.
  static Uint8List? _decodeHex(String? hex) {
    if (hex == null || hex.isEmpty || hex.length.isOdd) return null;
    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      final byte = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (byte == null) return null;
      bytes[i] = byte;
    }
    return bytes;
  }

  /// Fills in a trip's date range from the dives that belong to it.
  ///
  /// Only Submersion's own export writes `<dateoftrip>`. A Subsurface trip
  /// carries no dates at all, and an undated trip lands in the library dated
  /// the day of the import. The trip's dives cover the same days, so derive
  /// the range from them, falling back to the date Subsurface embeds in the
  /// trip name when none of its dives were imported.
  void _applyTripDateRanges(
    List<Map<String, dynamic>> trips,
    List<Map<String, dynamic>> dives,
  ) {
    final undatedTrips = trips
        .where((trip) => trip['startDate'] == null || trip['endDate'] == null)
        .toList();
    if (undatedTrips.isEmpty) {
      _dropTripNameDates(trips);
      return;
    }

    // One pass over the dives, so a large logbook does not pay for a scan per
    // trip.
    final ranges = <String, ({DateTime earliest, DateTime latest})>{};
    for (final dive in dives) {
      final tripRef = dive['tripRef'] as String?;
      final diveDateTime = dive['dateTime'] as DateTime?;
      if (tripRef == null || diveDateTime == null) continue;
      final range = ranges[tripRef];
      ranges[tripRef] = range == null
          ? (earliest: diveDateTime, latest: diveDateTime)
          : (
              earliest: diveDateTime.isBefore(range.earliest)
                  ? diveDateTime
                  : range.earliest,
              latest: diveDateTime.isAfter(range.latest)
                  ? diveDateTime
                  : range.latest,
            );
    }

    for (final trip in undatedTrips) {
      final uddfId = trip['uddfId'] as String?;
      final range = uddfId == null ? null : ranges[uddfId];
      // A trip exported with no dates takes only its dives' days, since
      // dives win; with none it stays undated (issue #5287).
      final nameDate = trip[tripDatesNotSetKey] == true
          ? null
          : trip['_nameDate'] as DateTime?;
      final start = range?.earliest ?? nameDate;
      final end = range?.latest ?? nameDate;
      // Trip dates are calendar days in the diver's own frame, while dive
      // datetimes are wall clocks flagged UTC, so carry the components across
      // rather than the instant.
      if (trip['startDate'] == null && start != null) {
        trip['startDate'] = DateTime(start.year, start.month, start.day);
      }
      if (trip['endDate'] == null && end != null) {
        trip['endDate'] = DateTime(end.year, end.month, end.day);
      }
    }

    _dropTripNameDates(trips);
  }

  /// Drops the date recovered from a trip's name once it has been used.
  ///
  /// These maps travel across layers, and the payload merger copies every key
  /// it finds when folding a duplicate trip from a second file, so a scratch
  /// key left behind does not stay local to parsing.
  void _dropTripNameDates(List<Map<String, dynamic>> trips) {
    for (final trip in trips) {
      trip.remove('_nameDate');
    }
  }

  Map<String, dynamic> _parseFullSite(XmlElement siteElement) {
    // Standard UDDF site fields first, then the Submersion extensions.
    final baseSite = _parseUddfSite(siteElement);
    return UddfImportParsers.parseFullSite(siteElement, baseSite);
  }

  Map<String, dynamic> _parseUddfSite(XmlElement siteElement) {
    final site = <String, dynamic>{};

    // Oceanic+ writes every site's own id as its <name> (#2938). That is a
    // placeholder, not a name, so the site is treated as unnamed.
    final name = UddfImportParsers.getElementText(siteElement, 'name');
    site['name'] = name == siteElement.getAttribute('id')?.trim() ? null : name;

    final geoElement = siteElement.findElements('geography').firstOrNull;
    if (geoElement != null) {
      final lat = UddfImportParsers.getElementText(geoElement, 'latitude');
      final lon = UddfImportParsers.getElementText(geoElement, 'longitude');
      if (lat != null && lon != null) {
        site['latitude'] = double.tryParse(lat);
        site['longitude'] = double.tryParse(lon);
      }
    }

    site['country'] = UddfImportParsers.getElementText(siteElement, 'country');
    site['region'] = UddfImportParsers.getElementText(siteElement, 'state');
    final minDepth = UddfImportParsers.getElementText(
      siteElement,
      'minimumdepth',
    );
    if (minDepth != null) {
      site['minDepth'] = double.tryParse(minDepth);
    }
    final maxDepth = UddfImportParsers.getElementText(
      siteElement,
      'maximumdepth',
    );
    if (maxDepth != null) {
      site['maxDepth'] = double.tryParse(maxDepth);
    }
    site['description'] = UddfImportParsers.getElementText(
      siteElement,
      'notes',
    );

    // Extract MacDive-specific site fields
    final siteId = siteElement.getAttribute('id');
    if (siteId != null && siteId.isNotEmpty) {
      site['sourceUuid'] = siteId;
    }

    for (final entry in const {
      'watertype': 'waterType',
      'bodyofwater': 'bodyOfWater',
      'difficulty': 'difficulty',
    }.entries) {
      final v = UddfImportParsers.getElementText(siteElement, entry.key);
      if (v != null && v.isNotEmpty) {
        site[entry.value] = v;
      }
    }

    return site;
  }

  /// Pairs the inline `<buddy>` [name] on one dive with a declared person
  /// ([buddies], keyed by `<buddy id>`), case-insensitively, and returns
  /// whether it found one.
  ///
  /// Submersion's export links each participant and also names them
  /// inline, so a name first pairs with a person the dive already links
  /// ([buddyRefs]) and no earlier name took ([paired]); otherwise it would
  /// come back as a second, unmatched person (#1806). Only then does it
  /// link a declared person the dive does not link yet, as third-party
  /// files may name people inline only.
  static bool _pairInlineBuddy(
    String name,
    Map<String, Map<String, dynamic>> buddies,
    List<String> buddyRefs,
    Set<String> paired,
  ) {
    final key = name.toLowerCase();
    final namesakes = [
      for (final entry in buddies.entries)
        if ((entry.value['name'] as String?)?.toLowerCase() == key) entry.key,
    ];
    final linked = namesakes
        .where((ref) => buddyRefs.contains(ref) && !paired.contains(ref))
        .firstOrNull;
    final ref =
        linked ?? namesakes.where((r) => !buddyRefs.contains(r)).firstOrNull;
    if (ref == null) return false;
    if (linked == null) buddyRefs.add(ref);
    paired.add(ref);
    return true;
  }

  Map<String, dynamic> _parseFullDive(
    XmlElement diveElement,
    Map<String, Map<String, dynamic>> sites,
    Map<String, Map<String, dynamic>> buddies,
    Map<String, GasMix> gasMixes,
    Map<String, Map<String, int>> decoModels,
    Map<String, Map<String, String>> diveComputers,
    UddfDiveBases diveBases, {
    required double cnsPercentPerUnit,
  }) {
    // Standard UDDF dive fields first, then the Submersion extensions.
    final diveData = _parseUddfDive(
      diveElement,
      sites,
      buddies,
      gasMixes,
      decoModels,
      diveComputers,
      diveBases,
      cnsPercentPerUnit: cnsPercentPerUnit,
    );
    UddfImportParsers.dropInventedSubmersionProfile(diveElement, diveData);

    // Capture the source UUID from the <dive> element's id attribute so
    // downstream consumers (e.g., dive_data_sources sidecar) can persist it.
    final diveId = diveElement.getAttribute('id');
    if (diveId != null && diveId.isNotEmpty) {
      diveData['sourceUuid'] = diveId;
    }

    // Declared people an inline <buddy> name has already paired with (see
    // _pairInlineBuddy), shared by the before- and after-dive passes.
    final pairedInline = <String>{};

    // Parse additional fields from informationbeforedive
    final beforeElement = diveElement
        .findElements('informationbeforedive')
        .firstOrNull;
    if (beforeElement != null) {
      // The names in <divemaster> become dive guide links rather than
      // free text on the dive (issue #1737).
      final leaderNames = UddfImportParsers.getElementText(
        beforeElement,
        'divemaster',
      );
      if (leaderNames != null) {
        UddfBuddyRoles.recordLeaderText(diveData, leaderNames);
      }

      final diveTypeElements = beforeElement.findElements('divetype').toList();
      if (diveTypeElements.isNotEmpty) {
        // The element text alongside the id it mapped to. A type the mapper
        // did not recognise is preserved as its slug (#2203), and
        // _harvestCustomDiveTypes needs the diver's own spelling to name the
        // custom type it creates for it.
        final named = <String, String>{};
        for (final e in diveTypeElements) {
          final text = e.innerText.trim();
          final id = _parseDiveType(text);
          if (!named.containsKey(id)) named[id] = text;
        }
        diveData['diveTypeIds'] = named.keys.toList();
        diveData['diveTypeNames'] = named;
      }

      final entryType = UddfImportParsers.getElementText(
        beforeElement,
        'entrytype',
      );
      if (entryType != null) {
        diveData['entryMethod'] = UddfImportParsers.parseEnumValue(
          entryType,
          enums.EntryMethod.values,
        );
      }

      // The dive's own entry fix, under the keys every other import format
      // uses for it (#1735).
      if (UddfImportParsers.parseDiveGps(beforeElement, 'entry')
          case final fix?) {
        diveData['latitude'] = fix.latitude;
        diveData['longitude'] = fix.longitude;
      }

      // Parse dive mode
      final diveMode = UddfImportParsers.parseDiveModeIn(beforeElement);
      if (diveMode != null) {
        diveData['diveMode'] = diveMode;
      }

      // Parse planned dive flag
      final isPlanned = UddfImportParsers.getElementText(
        beforeElement,
        'isplanned',
      );
      if (isPlanned?.toLowerCase() == 'true') {
        diveData['isPlanned'] = true;
      }

      // Draft dive flag (issue #637)
      final isDraft = UddfImportParsers.getElementText(
        beforeElement,
        'isdraft',
      );
      if (isDraft?.toLowerCase() == 'true') {
        diveData['isDraft'] = true;
      }

      // The logbook owner's own role on the dive (custom element). The
      // importer checks the id against the database, since a dives-only
      // file declares no custom roles yet may name one already present.
      // One element per role since issue #1221, in DiveRoleSet order.
      final diverRoles = [
        for (final element in beforeElement.findElements('diverrole'))
          if (element.innerText.trim() case final id when id.isNotEmpty) id,
      ];
      if (diverRoles.isNotEmpty) diveData['diverRoleIds'] = diverRoles;

      // Parse entry time
      final entryTime = UddfImportParsers.getElementText(
        beforeElement,
        'entrytime',
      );
      // The wall clock flagged UTC, as <datetime> reads: read as an instant,
      // a time with no zone came back local and an offset moved it, so the
      // entry stood hours off the start (issue #5702).
      if (entryTime != null) {
        diveData['entryTime'] = UddfImportParsers.parseDiveDateTime(entryTime);
      }

      // Parse altitude for altitude diving
      final altitudeText = UddfImportParsers.getElementText(
        beforeElement,
        'altitude',
      );
      if (altitudeText != null) {
        final altitudeMeters = double.tryParse(altitudeText);
        if (altitudeMeters != null && altitudeMeters > 0) {
          diveData['altitude'] = altitudeMeters;
        }
      }

      // Extract link references for trip, dive center, and buddies
      final buddyRefs = <String>[];
      final courseRefs = <String>[];
      final unmatchedBuddyNames = <String>[];
      for (final linkElement in beforeElement.findElements('link')) {
        final ref = linkElement.getAttribute('ref');
        if (ref != null) {
          if (ref.startsWith('trip_')) {
            diveData['tripRef'] = ref;
          } else if (ref.startsWith('center_')) {
            diveData['diveCenterRef'] = ref;
          } else if (ref.startsWith('course_')) {
            // A dive can be in several courses (#2515).
            courseRefs.add(ref);
          } else if (ref.startsWith('buddy_') || buddies.containsKey(ref)) {
            // Handle both our format (buddy_xxx) and other formats (e.g., Subsurface idp...)
            buddyRefs.add(ref);
          }
        }
      }

      if (courseRefs.isNotEmpty) {
        diveData['courseRefs'] = courseRefs;
        diveData['courseRef'] = courseRefs.first;
      }

      // Subsurface points a dive at its trip with <tripmembership>, and its
      // generated trip ids carry none of the prefixes the <link> handling
      // above keys on. Read after the links, so that where a file somehow
      // carries both, the UDDF-standard element is the one that decides.
      final tripMembershipRef = beforeElement
          .findElements('tripmembership')
          .firstOrNull
          ?.getAttribute('ref');
      if (tripMembershipRef != null && tripMembershipRef.isNotEmpty) {
        diveData['tripRef'] = tripMembershipRef;
      }

      // Also parse inline buddy elements in informationbeforedive
      for (final buddyElement in beforeElement.findElements('buddy')) {
        final personalElement = buddyElement
            .findElements('personal')
            .firstOrNull;
        if (personalElement != null) {
          final firstName = UddfImportParsers.getElementText(
            personalElement,
            'firstname',
          );
          final lastName = UddfImportParsers.getElementText(
            personalElement,
            'lastname',
          );
          final buddyName = [
            firstName,
            lastName,
          ].whereType<String>().where((s) => s.isNotEmpty).join(' ').trim();
          if (buddyName.isNotEmpty) {
            final found = _pairInlineBuddy(
              buddyName,
              buddies,
              buddyRefs,
              pairedInline,
            );
            // Track unmatched names to create buddies during import
            if (!found && !unmatchedBuddyNames.contains(buddyName)) {
              unmatchedBuddyNames.add(buddyName);
            }
          }
        }
      }

      if (buddyRefs.isNotEmpty) {
        diveData['buddyRefs'] = buddyRefs;
      }
      if (unmatchedBuddyNames.isNotEmpty) {
        diveData['unmatchedBuddyNames'] = unmatchedBuddyNames;
      }
    }

    // Parse additional fields from informationafterdive
    final afterElement = diveElement
        .findElements('informationafterdive')
        .firstOrNull;
    if (afterElement != null) {
      // MacDive-specific string fields that the standard UDDF parser ignores.
      // Element local name -> diveData map key.
      for (final entry in const {
        'weather': 'weather',
        ...UddfDiveLogistics.elementToMapKey,
      }.entries) {
        final text = UddfImportParsers.getElementText(afterElement, entry.key);
        if (text != null && text.isNotEmpty) {
          diveData[entry.value] = text;
        }
      }

      final waterType = UddfImportParsers.getElementText(
        afterElement,
        'watertype',
      );
      if (waterType != null) {
        diveData['waterType'] = UddfImportParsers.parseEnumValue(
          waterType,
          enums.WaterType.values,
        );
      }

      // User-defined key:value fields, as both Submersion writers put them.
      final customFields = UddfDiveCustomFields.parse(afterElement);
      if (customFields.isNotEmpty) {
        diveData[UddfDiveCustomFields.mapKey] = customFields;
      }

      final currentDir = UddfImportParsers.getElementText(
        afterElement,
        'currentdirection',
      );
      if (currentDir != null) {
        diveData['currentDirection'] = UddfImportParsers.parseEnumValue(
          currentDir,
          enums.CurrentDirection.values,
        );
      }

      final currentStrength = UddfImportParsers.getElementText(
        afterElement,
        'currentstrength',
      );
      if (currentStrength != null) {
        diveData['currentStrength'] = UddfImportParsers.parseEnumValue(
          currentStrength,
          enums.CurrentStrength.values,
        );
      }

      final exposureProtection = UddfImportParsers.getElementText(
        afterElement,
        'exposureprotection',
      );
      if (exposureProtection != null) {
        diveData['exposureProtection'] = UddfImportParsers.parseEnumValue(
          exposureProtection,
          enums.ExposureProtection.values,
        );
      }

      final swellHeight = UddfImportParsers.getElementText(
        afterElement,
        'swellheight',
      );
      if (swellHeight != null) {
        diveData['swellHeight'] = double.tryParse(swellHeight);
      }

      final exitType = UddfImportParsers.getElementText(
        afterElement,
        'exittype',
      );
      if (exitType != null) {
        diveData['exitMethod'] = UddfImportParsers.parseEnumValue(
          exitType,
          enums.EntryMethod.values,
        );
      }

      if (UddfImportParsers.parseDiveGps(afterElement, 'exit')
          case final fix?) {
        diveData['exitLatitude'] = fix.latitude;
        diveData['exitLongitude'] = fix.longitude;
      }

      // Parse weight used
      final weightElement = afterElement.findElements('weightused').firstOrNull;
      if (weightElement != null) {
        final amount = UddfImportParsers.getElementText(
          weightElement,
          'amount',
        );
        if (amount != null) {
          diveData['weightAmount'] = double.tryParse(amount);
        }
        final weightType = UddfImportParsers.getElementText(
          weightElement,
          'type',
        );
        if (weightType != null) {
          diveData['weightType'] = UddfImportParsers.parseEnumValue(
            weightType,
            enums.WeightType.values,
          );
        }
      }

      // Parse sightings
      final sightingsElement = afterElement
          .findElements('sightings')
          .firstOrNull;
      if (sightingsElement != null) {
        final sightingsList = <Map<String, dynamic>>[];
        for (final sightingElement in sightingsElement.findElements(
          'sighting',
        )) {
          final sighting = <String, dynamic>{};
          sighting['speciesRef'] = sightingElement.getAttribute('speciesref');
          // An exact count, a Submersion abundance, or neither (Seen).
          sighting.addAll(UddfSightingAmount.parse(sightingElement));
          sighting.addAll(UddfSightingTime.parse(sightingElement));
          sighting['notes'] =
              UddfImportParsers.getElementText(sightingElement, 'notes') ?? '';
          sightingsList.add(sighting);
        }
        if (sightingsList.isNotEmpty) {
          diveData['sightings'] = sightingsList;
        }
      }

      // Parse tag references
      final tagsElement = afterElement.findElements('tags').firstOrNull;
      if (tagsElement != null) {
        final tagRefs = <String>[];
        for (final tagRefElement in tagsElement.findElements('tagref')) {
          final tagRef = tagRefElement.innerText.trim();
          if (tagRef.isNotEmpty) {
            tagRefs.add(tagRef);
          }
        }
        if (tagRefs.isNotEmpty) {
          diveData['tagRefs'] = tagRefs;
        }
      }

      // Parse inline buddy elements and match to buddy records
      // This handles dive computer exports that embed buddy info directly
      final existingBuddyRefs = (diveData['buddyRefs'] as List<String>?) ?? [];
      final existingUnmatched =
          (diveData['unmatchedBuddyNames'] as List<String>?) ?? [];
      final buddyRefs = List<String>.from(existingBuddyRefs);
      final unmatchedBuddyNames = List<String>.from(existingUnmatched);
      for (final buddyElement in afterElement.findElements('buddy')) {
        final personalElement = buddyElement
            .findElements('personal')
            .firstOrNull;
        if (personalElement != null) {
          final firstName = UddfImportParsers.getElementText(
            personalElement,
            'firstname',
          );
          final lastName = UddfImportParsers.getElementText(
            personalElement,
            'lastname',
          );
          final buddyName = [
            firstName,
            lastName,
          ].whereType<String>().where((s) => s.isNotEmpty).join(' ').trim();
          if (buddyName.isNotEmpty) {
            final found = _pairInlineBuddy(
              buddyName,
              buddies,
              buddyRefs,
              pairedInline,
            );
            // Track unmatched names to create buddies during import
            if (!found && !unmatchedBuddyNames.contains(buddyName)) {
              unmatchedBuddyNames.add(buddyName);
            }
          }
        }
      }
      if (buddyRefs.isNotEmpty) {
        diveData['buddyRefs'] = buddyRefs;
      }
      if (unmatchedBuddyNames.isNotEmpty) {
        diveData['unmatchedBuddyNames'] = unmatchedBuddyNames;
      }

      // Parse isFavorite
      final isFavorite = UddfImportParsers.getElementText(
        afterElement,
        'isfavorite',
      );
      if (isFavorite?.toLowerCase() == 'true') {
        diveData['isFavorite'] = true;
      }

      // Statistics exclusion. Absent means included, so a document from
      // another application never arrives pre-excluded.
      final excludedFromStats = UddfImportParsers.getElementText(
        afterElement,
        'excludedfromstats',
      );
      if (excludedFromStats?.toLowerCase() == 'true') {
        diveData['excludedFromStats'] = true;
      }
      final excludedFromGasStats = UddfImportParsers.getElementText(
        afterElement,
        'excludedfromgasstats',
      );
      if (excludedFromGasStats?.toLowerCase() == 'true') {
        diveData['excludedFromGasStats'] = true;
      }
      final recordingValidity = UddfImportParsers.getElementText(
        afterElement,
        'recordingvalidity',
      );
      if (recordingValidity != null &&
          {
            'valid',
            'nonExposure',
            'uncertainExposure',
          }.contains(recordingValidity)) {
        diveData['recordingValidity'] = recordingValidity;
      }
      final gasSwitchesEdited = UddfImportParsers.getElementText(
        afterElement,
        'gasswitchesedited',
      );
      if (gasSwitchesEdited?.toLowerCase() == 'true') {
        diveData['gasSwitchesEdited'] = true;
      }
      final handSetFields = UddfImportParsers.getElementText(
        afterElement,
        'handsetfields',
      );
      if (handSetFields != null && handSetFields.isNotEmpty) {
        diveData['handSetFields'] = handSetFields;
      }
      final mediaTimeOffset = int.tryParse(
        UddfImportParsers.getElementText(afterElement, 'mediatimeoffset') ?? '',
      );
      // A value no camera could be out by is a damaged file, not a shift.
      if (mediaTimeOffset != null &&
          DiveMediaClock.isValidOffset(mediaTimeOffset)) {
        diveData['mediaTimeOffsetSeconds'] = mediaTimeOffset;
      }
      // The cylinders the diver removed (issue #5520), resolved against the
      // restored sources by the importer.
      final removedCylinders = UddfRemovedCylinders.read(afterElement);
      if (removedCylinders != null) {
        diveData['removedCylinders'] = removedCylinders;
      }

      // Parse additional weights (app-specific, beyond single weight)
      final weightsElement = afterElement.findElements('weights').firstOrNull;
      if (weightsElement != null) {
        final weightsList = <Map<String, dynamic>>[];
        for (final weightElement in weightsElement.findElements('weight')) {
          final weight = <String, dynamic>{};
          final amount = UddfImportParsers.getElementText(
            weightElement,
            'amount',
          );
          if (amount != null) {
            weight['amount'] = double.tryParse(amount);
          }
          final type = UddfImportParsers.getElementText(weightElement, 'type');
          if (type != null) {
            weight['type'] = UddfImportParsers.parseEnumValue(
              type,
              enums.WeightType.values,
            );
          }
          weight['notes'] =
              UddfImportParsers.getElementText(weightElement, 'notes') ?? '';
          weight['label'] =
              UddfImportParsers.getElementText(weightElement, 'label') ?? '';
          weight['side'] = UddfImportParsers.getElementText(
            weightElement,
            'side',
          );
          weightsList.add(weight);
        }
        if (weightsList.isNotEmpty) {
          diveData['weights'] = weightsList;
        }
      }

      // Parse profile events (app-specific)
      final eventsElement = afterElement
          .findElements('profileevents')
          .firstOrNull;
      if (eventsElement != null) {
        final eventsList = <Map<String, dynamic>>[];
        for (final eventElement in eventsElement.findElements('event')) {
          final event = <String, dynamic>{};
          final time = UddfImportParsers.getElementText(eventElement, 'time');
          if (time != null) {
            event['timestamp'] = UddfImportParsers.parseUddfInt(time);
          }
          final eventType = UddfImportParsers.getElementText(
            eventElement,
            'eventtype',
          );
          if (eventType != null) {
            event['eventType'] = eventType;
          }
          final id = UddfImportParsers.getElementText(eventElement, 'id');
          if (id != null && id.isNotEmpty) {
            event['id'] = id;
          }
          final source = UddfImportParsers.getElementText(
            eventElement,
            'source',
          );
          if (source != null && source.isNotEmpty) {
            event['source'] = source;
          }
          final severity = UddfImportParsers.getElementText(
            eventElement,
            'severity',
          );
          if (severity != null) {
            event['severity'] = severity;
          }
          final depth = UddfImportParsers.getElementText(eventElement, 'depth');
          if (depth != null) {
            event['depth'] = double.tryParse(depth);
          }
          final value = UddfImportParsers.getElementText(eventElement, 'value');
          if (value != null) {
            event['value'] = double.tryParse(value);
          }
          event['description'] = UddfImportParsers.getElementText(
            eventElement,
            'description',
          );
          event['tankRef'] = UddfImportParsers.getElementText(
            eventElement,
            'tankref',
          );
          // Which <source> recorded the computer that logged it, resolved
          // once the source rows are restored, as for a gas switch.
          final computer = UddfImportParsers.getElementText(
            eventElement,
            'computer',
          );
          if (computer != null) {
            event['computerOrdinal'] = int.tryParse(computer);
          }
          eventsList.add(event);
        }
        if (eventsList.isNotEmpty) {
          diveData['profileEvents'] = eventsList;
        }
      }

      // Parse gas switches
      final switchesElement = afterElement
          .findElements('gasswitches')
          .firstOrNull;
      if (switchesElement != null) {
        final switchesList = <Map<String, dynamic>>[];
        for (final gsElement in switchesElement.findElements('gasswitch')) {
          final gs = <String, dynamic>{};
          final time = UddfImportParsers.getElementText(gsElement, 'time');
          if (time != null) {
            gs['timestamp'] = UddfImportParsers.parseUddfInt(time);
          }
          final depth = UddfImportParsers.getElementText(gsElement, 'depth');
          if (depth != null) {
            gs['depth'] = double.tryParse(depth);
          }
          gs['tankRef'] = UddfImportParsers.resolveGasSwitchTankRef(
            UddfImportParsers.getElementText(gsElement, 'tankref'),
            (diveData['tanks'] as List<Map<String, dynamic>>?) ?? const [],
          );
          gs['gasMix'] = UddfImportParsers.getElementText(gsElement, 'gasmix');
          final o2 = UddfImportParsers.getElementText(gsElement, 'o2fraction');
          if (o2 != null) {
            gs['o2Fraction'] = double.tryParse(o2);
          }
          final he = UddfImportParsers.getElementText(gsElement, 'hefraction');
          if (he != null) {
            gs['heFraction'] = double.tryParse(he);
          }
          // Which <source> of the dive recorded the computer that logged the
          // switch (issue #3966), resolved once the source rows are restored.
          final computer = UddfImportParsers.getElementText(
            gsElement,
            'computer',
          );
          if (computer != null) {
            gs['computerOrdinal'] = int.tryParse(computer);
          }
          switchesList.add(gs);
        }
        if (switchesList.isNotEmpty) {
          // Merge with waypoint-level <switchmix> entries already parsed
          // from the samples, for a file that carries both. The top-level
          // entry wins for a shared timestamp because it carries the richer
          // tankref/depth payload; waypoint-only timestamps (e.g. another
          // app's t=0 initial-mix marker) must survive.
          final existing =
              (diveData['gasSwitches'] as List<Map<String, dynamic>>?) ??
              const <Map<String, dynamic>>[];
          final seenTimestamps = switchesList
              .map((gs) => gs['timestamp'])
              .whereType<int>()
              .toSet();
          final merged = [
            ...switchesList,
            for (final gs in existing)
              if (gs['timestamp'] is! int ||
                  !seenTimestamps.contains(gs['timestamp']))
                gs,
          ];
          merged.sort((a, b) {
            final ta = a['timestamp'];
            final tb = b['timestamp'];
            if (ta is! int) return 1;
            if (tb is! int) return -1;
            return ta.compareTo(tb);
          });
          diveData['gasSwitches'] = merged;
        }
      }
    }

    // Parse rebreather section
    final rebreatherElement = diveElement
        .findElements('rebreather')
        .firstOrNull;
    if (rebreatherElement != null) {
      final diveMode = UddfImportParsers.parseDiveModeIn(rebreatherElement);
      if (diveMode != null) {
        diveData['diveMode'] = diveMode;
      }
      // CCR setpoints
      final spLow = UddfImportParsers.getElementText(
        rebreatherElement,
        'setpointlow',
      );
      if (spLow != null) diveData['setpointLow'] = double.tryParse(spLow);
      final spHigh = UddfImportParsers.getElementText(
        rebreatherElement,
        'setpointhigh',
      );
      if (spHigh != null) diveData['setpointHigh'] = double.tryParse(spHigh);
      final spDeco = UddfImportParsers.getElementText(
        rebreatherElement,
        'setpointdeco',
      );
      if (spDeco != null) diveData['setpointDeco'] = double.tryParse(spDeco);
      // SCR config
      final scrType = UddfImportParsers.getElementText(
        rebreatherElement,
        'scrtype',
      );
      if (scrType != null) {
        diveData['scrType'] = UddfImportParsers.parseEnumValue(
          scrType,
          enums.ScrType.values,
        );
      }
      final injRate = UddfImportParsers.getElementText(
        rebreatherElement,
        'scrinjectionrate',
      );
      if (injRate != null) {
        diveData['scrInjectionRate'] = double.tryParse(injRate);
      }
      final addRatio = UddfImportParsers.getElementText(
        rebreatherElement,
        'scradditionratio',
      );
      if (addRatio != null) {
        diveData['scrAdditionRatio'] = double.tryParse(addRatio);
      }
      diveData['scrOrificeSize'] = UddfImportParsers.getElementText(
        rebreatherElement,
        'scrorificesize',
      );
      final vo2 = UddfImportParsers.getElementText(
        rebreatherElement,
        'assumedvo2',
      );
      if (vo2 != null) diveData['assumedVo2'] = double.tryParse(vo2);
      // Diluent
      final dilO2 = UddfImportParsers.getElementText(
        rebreatherElement,
        'diluento2',
      );
      if (dilO2 != null) diveData['diluentO2'] = double.tryParse(dilO2);
      final dilHe = UddfImportParsers.getElementText(
        rebreatherElement,
        'diluenthe',
      );
      if (dilHe != null) diveData['diluentHe'] = double.tryParse(dilHe);
      // Loop FO2
      final loopMin = UddfImportParsers.getElementText(
        rebreatherElement,
        'loopo2min',
      );
      if (loopMin != null) diveData['loopO2Min'] = double.tryParse(loopMin);
      final loopMax = UddfImportParsers.getElementText(
        rebreatherElement,
        'loopo2max',
      );
      if (loopMax != null) diveData['loopO2Max'] = double.tryParse(loopMax);
      final loopAvg = UddfImportParsers.getElementText(
        rebreatherElement,
        'loopo2avg',
      );
      if (loopAvg != null) diveData['loopO2Avg'] = double.tryParse(loopAvg);
      // Loop/scrubber
      final loopVol = UddfImportParsers.getElementText(
        rebreatherElement,
        'loopvolume',
      );
      if (loopVol != null) diveData['loopVolume'] = double.tryParse(loopVol);
      diveData['scrubberType'] = UddfImportParsers.getElementText(
        rebreatherElement,
        'scrubbertype',
      );
      final scrubDur = UddfImportParsers.getElementText(
        rebreatherElement,
        'scrubberdurationminutes',
      );
      if (scrubDur != null) {
        diveData['scrubberDurationMinutes'] = UddfImportParsers.parseUddfInt(
          scrubDur,
        );
      }
      final scrubRem = UddfImportParsers.getElementText(
        rebreatherElement,
        'scrubberremainingminutes',
      );
      if (scrubRem != null) {
        diveData['scrubberRemainingMinutes'] = UddfImportParsers.parseUddfInt(
          scrubRem,
        );
      }
    }

    // Oxygen sample data (setpoint, ppO2, per-cell readings) is parsed with
    // the rest of the waypoint in _parseUddfDive. Enriching the profile in a
    // second pass here would index waypoints against profile points, which
    // drift apart as soon as a waypoint is dropped for lacking a depth.

    return diveData;
  }

  /// Resolves a dive's `<link ref>` elements against the sites, buddies,
  /// deco models and dive computers the file declares.
  ///
  /// A ref matching none of them used to fall off the end of this chain
  /// without a word, which is how a logbook whose `<divesite>` block was lost
  /// imported every dive with no site and no notice (#2209). One that could
  /// have been a site now marks the dive with [_unresolvedSiteRefKey].
  void _applyDiveLinks(
    Iterable<XmlElement> links,
    Map<String, dynamic> diveData,
    List<String> buddyNames,
    Map<String, Map<String, dynamic>> sites,
    Map<String, Map<String, dynamic>> buddies,
    Map<String, Map<String, int>> decoModels,
    Map<String, Map<String, String>> diveComputers,
    UddfDiveBases diveBases,
  ) {
    var sawDanglingRef = false;
    for (final linkElement in links) {
      final ref = linkElement.getAttribute('ref');
      if (ref != null) {
        // Check if it's a site reference
        if (sites.containsKey(ref)) {
          diveData['site'] = sites[ref];
        }
        // Check if it's a buddy reference
        else if (buddies.containsKey(ref)) {
          final buddyName = buddies[ref]?['name'] as String?;
          if (buddyName != null && buddyName.isNotEmpty) {
            buddyNames.add(buddyName);
          }
        }
        // Check if it's a deco model reference (gradient factors)
        else if (decoModels.containsKey(ref)) {
          final model = decoModels[ref]!;
          if (model['gfLow'] != null && model['gfLow']! > 0) {
            diveData['gradientFactorLow'] = model['gfLow'];
          }
          if (model['gfHigh'] != null && model['gfHigh']! > 0) {
            diveData['gradientFactorHigh'] = model['gfHigh'];
          }
        }
        // Check if it's a dive computer reference
        else if (diveComputers.containsKey(ref)) {
          final computer = diveComputers[ref]!;
          if (computer['model']?.isNotEmpty == true) {
            diveData['diveComputerModel'] = computer['model'];
          }
          if (computer['serial']?.isNotEmpty == true) {
            diveData['diveComputerSerial'] = computer['serial'];
          }
          if (computer['firmware']?.isNotEmpty == true) {
            diveData['diveComputerFirmware'] = computer['firmware'];
          }
          if (computer['manufacturer']?.isNotEmpty == true) {
            diveData['diveComputerManufacturer'] = computer['manufacturer'];
          }
        }
        // A dive base the file declares is the dive's center (#6149), and
        // not a lost site.
        else if (diveBases.declares(ref)) {
          if (diveBases.hasCenter(ref)) diveData['diveCenterRef'] ??= ref;
        } else if (!_isNonSiteRef(ref)) {
          sawDanglingRef = true;
        }
      }
    }

    // A dangling ref only counts against the dive when nothing else gave
    // it a site: a file may legitimately link something this parser does
    // not read, and that is not a lost location.
    if (sawDanglingRef && diveData['site'] == null) {
      diveData[_unresolvedSiteRefKey] = true;
    }
  }

  /// Reads one `<dive>`'s standard UDDF fields.
  ///
  /// [cnsPercentPerUnit] is the file's waypoint `<cns>` unit, from
  /// [uddfCnsPercentPerUnit]; [uddfCnsPercent] turns each reading into
  /// percent with it.
  Map<String, dynamic> _parseUddfDive(
    XmlElement diveElement,
    Map<String, Map<String, dynamic>> sites,
    Map<String, Map<String, dynamic>> buddies,
    Map<String, GasMix> gasMixes,
    Map<String, Map<String, int>> decoModels,
    Map<String, Map<String, String>> diveComputers,
    UddfDiveBases diveBases, {
    required double cnsPercentPerUnit,
  }) {
    final diveData = <String, dynamic>{};
    final buddyNames = <String>[];

    // Parse information before dive
    final beforeElement = diveElement
        .findElements('informationbeforedive')
        .firstOrNull;
    if (beforeElement != null) {
      final dateTimeText = UddfImportParsers.getElementText(
        beforeElement,
        'datetime',
      );
      if (dateTimeText != null) {
        diveData['dateTime'] = UddfImportParsers.parseDiveDateTime(
          dateTimeText,
        );
      }

      final diveNumText = UddfImportParsers.getElementText(
        beforeElement,
        'divenumber',
      );
      if (diveNumText != null) {
        diveData['diveNumber'] = UddfImportParsers.parseUddfInt(diveNumText);
      }

      final airTempText = UddfImportParsers.getElementText(
        beforeElement,
        'airtemperature',
      );
      if (airTempText != null) {
        // UDDF stores temps in Kelvin
        final kelvin = double.tryParse(airTempText);
        if (kelvin != null) {
          final celsius = kelvin - 273.15;
          // Validate reasonable air temperature range (-40C to 50C)
          // Shearwater may incorrectly encode Fahrenheit as Kelvin (adding 273.15 to F instead of C)
          if (celsius >= -40 && celsius <= 50) {
            diveData['airTemp'] = celsius;
          }
        }
      }

      // Wind, cloud, rain, conditions, humidity and description (#5578,
      // #5680).
      diveData.addAll(UddfDiveWeather.read(beforeElement));

      // Check for atmospheric/surface pressure (standard UDDF uses 'atmosphericpressure', Shearwater uses 'surfacepressure')
      var atmPressureText = UddfImportParsers.getElementText(
        beforeElement,
        'atmosphericpressure',
      );
      atmPressureText ??= UddfImportParsers.getElementText(
        beforeElement,
        'surfacepressure',
      );
      if (atmPressureText != null) {
        // UDDF stores pressure in Pascal, convert to bar
        final pascal = double.tryParse(atmPressureText);
        if (pascal != null) {
          diveData['surfacePressure'] = pascal / 100000;
        }
      }

      // Parse surface interval before dive
      final surfaceIntervalElement = beforeElement
          .findElements('surfaceintervalbeforedive')
          .firstOrNull;
      if (surfaceIntervalElement != null) {
        final passedTimeText = UddfImportParsers.getElementText(
          surfaceIntervalElement,
          'passedtime',
        );
        if (passedTimeText != null) {
          final seconds = UddfImportParsers.parseUddfInt(passedTimeText);
          if (seconds != null && seconds > 0) {
            diveData['surfaceInterval'] = Duration(seconds: seconds);
          }
        }
      }

      // Parse equipment used (e.g., lead weight, dive computer, equipment refs)
      final equipmentElement = beforeElement
          .findElements('equipmentused')
          .firstOrNull;
      if (equipmentElement != null) {
        final leadText = UddfImportParsers.getElementText(
          equipmentElement,
          'leadquantity',
        );
        if (leadText != null) {
          final leadKg = UddfImportParsers.parseUddfDouble(leadText);
          if (leadKg != null) {
            diveData['weightUsed'] = leadKg;
          }
        }

        // Parse equipment references (both <equipmentref> and <link ref="..."/>)
        final equipmentRefs = <String>[];

        // Collect <equipmentref> elements
        for (final equipRef in equipmentElement.findElements('equipmentref')) {
          final ref = equipRef.innerText.trim();
          if (ref.isNotEmpty) {
            equipmentRefs.add(ref);
          }
        }

        // Collect <link ref="..."/> elements from equipmentused
        for (final linkElement in equipmentElement.findElements('link')) {
          final ref = linkElement.getAttribute('ref');
          if (ref != null && ref.isNotEmpty && !equipmentRefs.contains(ref)) {
            equipmentRefs.add(ref);
          }
        }

        if (equipmentRefs.isNotEmpty) {
          diveData['equipmentRefs'] = equipmentRefs;
        }
      }

      // UDDF allows a <link> either inside <informationbeforedive> or
      // directly under <dive>. Inner links are walked first, so a resolving
      // one still wins over a dangling outer one rather than the last read
      // winning. A dive with no <informationbeforedive> walks its outer
      // links in the else branch below.
      _applyDiveLinks(
        [
          ...beforeElement.findElements('link'),
          ...diveElement.findElements('link'),
        ],
        diveData,
        buddyNames,
        sites,
        buddies,
        decoModels,
        diveComputers,
        diveBases,
      );

      // Also check equipmentused for dive computer links (Shearwater style)
      if (equipmentElement != null) {
        for (final linkElement in equipmentElement.findElements('link')) {
          final ref = linkElement.getAttribute('ref');
          if (ref != null && diveComputers.containsKey(ref)) {
            final computer = diveComputers[ref]!;
            if (computer['model']?.isNotEmpty == true) {
              diveData['diveComputerModel'] = computer['model'];
            }
            if (computer['serial']?.isNotEmpty == true) {
              diveData['diveComputerSerial'] = computer['serial'];
            }
            if (computer['firmware']?.isNotEmpty == true) {
              diveData['diveComputerFirmware'] = computer['firmware'];
            }
            if (computer['manufacturer']?.isNotEmpty == true) {
              diveData['diveComputerManufacturer'] = computer['manufacturer'];
            }
          }
        }
      }
    } else {
      // The link walk above sat inside this block alone, so a dive with no
      // <informationbeforedive> never had even its direct <link>s read, and
      // a dangling one raised no notice (#2209).
      _applyDiveLinks(
        diveElement.findElements('link'),
        diveData,
        buddyNames,
        sites,
        buddies,
        decoModels,
        diveComputers,
        diveBases,
      );
    }

    // Also parse equipment refs from informationafterdive (if they exist there)
    final afterDiveElement = diveElement
        .findElements('informationafterdive')
        .firstOrNull;
    if (afterDiveElement != null) {
      final afterEquipmentElement = afterDiveElement
          .findElements('equipmentused')
          .firstOrNull;
      if (afterEquipmentElement != null) {
        // Get existing refs if any (from beforeElement)
        final existingRefs =
            (diveData['equipmentRefs'] as List<String>?) ?? <String>[];

        // Collect <link ref="..."/> elements from afterDiveElement.equipmentused
        for (final linkElement in afterEquipmentElement.findElements('link')) {
          final ref = linkElement.getAttribute('ref');
          if (ref != null && ref.isNotEmpty && !existingRefs.contains(ref)) {
            existingRefs.add(ref);
          }
        }

        // Collect <equipmentref> elements from afterDiveElement.equipmentused
        for (final equipRef in afterEquipmentElement.findElements(
          'equipmentref',
        )) {
          final ref = equipRef.innerText.trim();
          if (ref.isNotEmpty && !existingRefs.contains(ref)) {
            existingRefs.add(ref);
          }
        }

        if (existingRefs.isNotEmpty) {
          diveData['equipmentRefs'] = existingRefs;
        }

        // Lead weight, when the exporter put <equipmentused> here rather
        // than in <informationbeforedive>. UDDF is ambiguous about which
        // half of the dive owns the element and exporters disagree
        // (Oceanic Plus and MacDive both write it after), so it is read
        // from whichever side supplies it. The before-dive value wins to
        // keep this a fallback rather than an override.
        if (diveData['weightUsed'] == null) {
          final leadText = UddfImportParsers.getElementText(
            afterEquipmentElement,
            'leadquantity',
          );
          if (leadText != null) {
            final leadKg = UddfImportParsers.parseUddfDouble(leadText);
            if (leadKg != null) {
              diveData['weightUsed'] = leadKg;
            }
          }
        }
      }
    }

    // Parse tank data
    final tankEntries = <UddfTankEntry>[];
    for (final tankDataElement in diveElement.findElements('tankdata')) {
      final tankInfo = <String, dynamic>{};

      // Capture tank ID for reference mapping (used by waypoint tankpressure refs)
      final rawTankId = tankDataElement.getAttribute('id');
      final tankId = rawTankId?.trim();
      if (tankId != null && tankId.isNotEmpty) {
        tankInfo['uddfTankId'] = tankId;
      } else {
        _logger.debug(
          'UDDF import: <tankdata> is missing or has empty/whitespace '
          'required "id" attribute; '
          'falling back to ordered tank ref resolution.',
        );
      }

      // Get tank volume. UDDF stores cubic meters; normalize to liters
      // with tolerance for non-conforming exporters (#158). An element that
      // declares its unit is converted exactly instead of being guessed at.
      final volumeElement = tankDataElement
          .findElements('tankvolume')
          .firstOrNull;
      final volumeText = volumeElement?.innerText.trim();
      if (volumeText != null && volumeText.isNotEmpty) {
        final rawVolume = double.tryParse(volumeText);
        tankInfo['volume'] = rawVolume == null
            ? null
            : normalizeUddfTankVolumeToLiters(
                rawVolume,
                strictCubicMeters:
                    volumeElement?.getAttribute('unit')?.toLowerCase() == 'm3',
              );
      }

      // Get linked gas mix
      final mixLink = tankDataElement.findElements('link').firstOrNull;
      if (mixLink != null) {
        final rawMixRef = mixLink.getAttribute('ref');
        final mixRef = rawMixRef?.trim();
        if (mixRef != null && mixRef.isNotEmpty) {
          // Record the UDDF gas-mix UUID on the tank so the importer can
          // resolve waypoint-level <switchmix ref> markers (which reference
          // gas mixes, not tanks) back to a tank for the gas_switches row.
          tankInfo['uddfGasMixRef'] = mixRef;
          if (gasMixes.containsKey(mixRef)) {
            tankInfo['gasMix'] = gasMixes[mixRef];
          }
        }
      }

      // Get start/end pressure if available
      final startPressureText = UddfImportParsers.getElementText(
        tankDataElement,
        'tankpressurebegin',
      );
      if (startPressureText != null) {
        // UDDF stores in Pascal, convert to bar
        final pascal = double.tryParse(startPressureText);
        if (pascal != null) {
          tankInfo['startPressure'] = pascal / 100000;
        }
      }

      final endPressureText = UddfImportParsers.getElementText(
        tankDataElement,
        'tankpressureend',
      );
      if (endPressureText != null) {
        final pascal = double.tryParse(endPressureText);
        if (pascal != null) {
          tankInfo['endPressure'] = pascal / 100000;
        }
      }

      // Get tank name
      final tankName = UddfImportParsers.getElementText(
        tankDataElement,
        'tankname',
      );
      if (tankName != null && tankName.isNotEmpty) {
        tankInfo['name'] = tankName;
      }

      // Get working pressure
      final workingPressureText = UddfImportParsers.getElementText(
        tankDataElement,
        'tankworkingpressure',
      );
      if (workingPressureText != null) {
        final pascal = double.tryParse(workingPressureText);
        if (pascal != null) {
          tankInfo['workingPressure'] = pascal / 100000;
        }
      }

      // Get tank role
      final tankRole = UddfImportParsers.getElementText(
        tankDataElement,
        'tankrole',
      );
      if (tankRole != null && tankRole.isNotEmpty) {
        tankInfo['role'] = tankRole;
      }

      // Get tank material
      final tankMaterial = UddfImportParsers.getElementText(
        tankDataElement,
        'tankmaterial',
      );
      if (tankMaterial != null && tankMaterial.isNotEmpty) {
        tankInfo['material'] = tankMaterial;
      }

      // Get tank order
      final tankOrder = UddfImportParsers.getElementText(
        tankDataElement,
        'tankorder',
      );
      if (tankOrder != null) {
        tankInfo['order'] = UddfImportParsers.parseUddfInt(tankOrder) ?? 0;
      }

      // Air-integration transmitter serial (app-specific, written by our
      // own export)
      final transmitterSerial = normalizeTransmitterSerial(
        UddfImportParsers.getElementText(tankDataElement, 'transmitterserial'),
      );
      if (transmitterSerial != null) {
        tankInfo['transmitterSerial'] = transmitterSerial;
      }

      // The computer's index of this cylinder (app-specific, written by our
      // own export), so a re-parse of the restored dive pairs it as the
      // original was paired. -1 is a row that takes no computer cylinder.
      final sourceTankIndex = int.tryParse(
        UddfImportParsers.getElementText(tankDataElement, 'sourcetankindex') ??
            '',
      );
      if (sourceTankIndex != null && sourceTankIndex >= -1) {
        tankInfo['sourceTankIndex'] = sourceTankIndex;
      }

      // The values the diver set by hand (app-specific, issue #5057)
      final handSetFields = UddfImportParsers.getElementText(
        tankDataElement,
        'handsetfields',
      );
      if (handSetFields != null && handSetFields.isNotEmpty) {
        tankInfo['handSetFields'] = handSetFields;
      }

      // Validate tank data before adding
      final startPressure = (tankInfo['startPressure'] as num?)?.toDouble();
      final endPressure = (tankInfo['endPressure'] as num?)?.toDouble();
      final volume = tankInfo['volume'] as double?;
      final workingPressure = (tankInfo['workingPressure'] as num?)?.toDouble();

      // Check if pressure data is valid (not both zero or nonsensical)
      final hasValidPressure =
          startPressure != null &&
          endPressure != null &&
          startPressure > kUddfMinTankPressureBar &&
          startPressure >= endPressure; // Start should be >= end

      // Only add tank if it has meaningful and valid data:
      // - Has valid pressure data (tank was actually used with realistic values)
      // - Or has volume with working pressure (physical tank specification)
      // - Or has a UDDF ID (might be referenced by waypoint pressure data)
      // Tanks with zero pressures or only gas mix references are often
      // placeholders from dive computers and should be skipped
      final hasUddfId = tankInfo['uddfTankId'] != null;
      final hasMeaningfulData =
          hasValidPressure ||
          (volume != null && volume > 0) ||
          (workingPressure != null && workingPressure > 0) ||
          hasUddfId; // Tank might be referenced by waypoint pressures

      // Skip tanks with both pressures at 0 or very low (unusable data)
      // But keep tanks with UDDF IDs as they may have waypoint pressure data
      final hasBadPressureData =
          !hasUddfId &&
          startPressure != null &&
          endPressure != null &&
          startPressure <= kUddfMinTankPressureBar &&
          endPressure <= kUddfMinTankPressureBar;

      tankEntries.add((
        tank: tankInfo,
        usable: hasMeaningfulData && !hasBadPressureData,
      ));
    }

    // The slot refs the samples carry (Shearwater Cloud's T1 to T4), each
    // with its first plausible reading: a placeholder whose transmitter
    // reported is a cylinder after all (issue #6188), and every ref is tied
    // to its cylinder by pressure below (issue #5500).
    final samplesElement = diveElement.findElements('samples').firstOrNull;
    final tankIds = {for (final e in tankEntries) e.tank['uddfTankId']};
    final waypointElements =
        samplesElement?.findElements('waypoint') ?? const <XmlElement>[];
    final firstReadingByRef = uddfFirstPlausibleReadings(
      waypointElements,
      skip: tankIds.contains,
    );
    final tanks = uddfReportingTanks(
      tankEntries,
      firstReadingByRef: firstReadingByRef,
      waypoints: waypointElements,
    );

    // If no tanks with meaningful data found, create a default tank from first gas mix
    if (tanks.isEmpty) {
      for (final tankDataElement in diveElement.findElements('tankdata')) {
        final mixLink = tankDataElement.findElements('link').firstOrNull;
        if (mixLink != null) {
          final mixRef = mixLink.getAttribute('ref');
          if (mixRef != null && gasMixes.containsKey(mixRef)) {
            tanks.add({'gasMix': gasMixes[mixRef]});
            break;
          }
        }
      }
    }

    // Build mapping from UDDF tank ref IDs to final tank indices
    // (after filtering, so indices match the actual tanks list order)
    final tankRefToIndex = <String, int>{};
    for (var i = 0; i < tanks.length; i++) {
      final uddfTankId = tanks[i]['uddfTankId'] as String?;
      if (uddfTankId != null) {
        tankRefToIndex[uddfTankId] = i;
      }
    }
    // Refs that name no tank id (Shearwater Cloud's T1 to T4) are tied to
    // their cylinder by begin pressure, then by order (issue #4347).
    final refRouter = UddfTankRefRouter(tanks);

    if (tanks.isNotEmpty) {
      diveData['tanks'] = tanks;
    }

    // Parse samples (dive profile)
    if (samplesElement != null) {
      final profile = <Map<String, dynamic>>[];
      // Gas switches emitted from waypoint-level <switchmix ref="..."/>.
      // MacDive marks deco gas changes on individual samples this way; we feed
      // them into the same `diveData['gasSwitches']` pipe as the top-level
      // <gasswitches> section so the importer has one consumer.
      final waypointGasSwitches = <Map<String, dynamic>>[];
      GasMix? currentMix;
      GasMix? pendingSwitchMix;
      double? lastWaypointCns;
      double? lastWaypointOtu;
      enums.DiveMode? waypointDiveMode;

      // Cell readings reference sensors declared once per document, so the
      // order is resolved before walking the samples.
      final document = diveElement.document;
      final o2SensorOrder = document == null
          ? const <String>[]
          : UddfImportParsers.parseO2SensorOrder(document);

      // Submersion's own writers mark the starting mix with a <switchmix> on
      // the first waypoint. It is not a switch: the backup carries the real
      // ones in <gasswitches> and every cylinder in <tankdata>, so reading it
      // as one added a gas switch to every dive and an air cylinder to a dive
      // with none (issue #1878). Other apps' markers are real switches.
      final submersionStartMarker = UddfImportParsers.writtenBySubmersion(
        diveElement,
      );
      // A dives-only export from before #1875 declares no <tankdata> at all,
      // so there the marker is still read as the dive's starting gas, the
      // only record of its cylinder, though never as a switch.
      final ignoreStartMarker =
          submersionStartMarker &&
          UddfImportParsers.documentDeclaresTanks(diveElement);

      // Every slot ref is tied by pressure before any falls back to order: a
      // transmitter's first sample can be its "no reading" value (#5500).
      refRouter.routeAll(firstReadingByRef);

      for (final (index, waypoint)
          in samplesElement.findElements('waypoint').indexed) {
        final point = <String, dynamic>{};

        final timeText = UddfImportParsers.getElementText(waypoint, 'divetime');
        if (timeText != null) {
          point['timestamp'] = UddfImportParsers.parseUddfInt(timeText) ?? 0;
        }

        final depthText = UddfImportParsers.getElementText(waypoint, 'depth');
        if (depthText != null) {
          point['depth'] = double.tryParse(depthText) ?? 0.0;
        }

        final tempText = UddfImportParsers.getElementText(
          waypoint,
          'temperature',
        );
        if (tempText != null) {
          final kelvin = double.tryParse(tempText);
          if (kelvin != null) {
            final celsius = kelvin - 273.15;
            // Validate reasonable water temperature range (-2C to 40C)
            if (celsius >= -2 && celsius <= 40) {
              point['temperature'] = celsius;
            }
          }
        }

        final isStartMarker = index == 0 && submersionStartMarker;
        final switchMix = (isStartMarker && ignoreStartMarker)
            ? null
            : waypoint.findElements('switchmix').firstOrNull;
        if (switchMix != null) {
          final rawMixRef = switchMix.getAttribute('ref');
          final mixRef = rawMixRef?.trim();
          // Skip emission entirely when the ref is empty or whitespace-only:
          // the importer would have no way to resolve such a dangling ref
          // back to a persisted tank row.
          if (mixRef != null && mixRef.isNotEmpty) {
            // Emit a gas switch entry for the importer to persist. Shape
            // matches the top-level <gasswitches> parser (timestamp/depth/
            // tankRef), plus `gasMixRef` so the importer can resolve the
            // MacDive-style gas-UUID reference to a tank.
            final timestamp = point['timestamp'] as int?;
            if (timestamp != null && !isStartMarker) {
              final entry = <String, dynamic>{
                'timestamp': timestamp,
                'gasMixRef': mixRef,
              };
              final depth = point['depth'];
              if (depth != null) {
                entry['depth'] = depth;
              }
              waypointGasSwitches.add(entry);
            }

            if (gasMixes.containsKey(mixRef)) {
              currentMix = gasMixes[mixRef];
              pendingSwitchMix = currentMix;

              if (tanks.length == 1) {
                UddfImportParsers.assignGasMixToTankIfMissing(
                  tanks: tanks,
                  tankIndex: 0,
                  gasMix: currentMix!,
                );
                pendingSwitchMix = null;
              }
            }
          }
        }

        // Parse tank pressure(s) with optional tank reference for multi-tank support
        // UDDF can have multiple tankpressure elements per waypoint (one per tank)
        final tankPressureElements = waypoint.findElements('tankpressure');
        final allTankPressures = <Map<String, dynamic>>[];

        for (final tankPressureElement in tankPressureElements) {
          final pressureText = tankPressureElement.descendants
              .whereType<XmlText>()
              .map((node) => node.value)
              .join()
              .trim();
          // UDDF stores pressure in Pascal, convert to bar
          final pascal = double.tryParse(pressureText);
          if (pascal != null) {
            final pressure = pascal / 100000;

            // Extract tank reference to determine which tank this pressure belongs to
            final tankRef = tankPressureElement.getAttribute('ref');
            int tankIdx;
            if (tankRef != null && tankRefToIndex.containsKey(tankRef)) {
              tankIdx = tankRefToIndex[tankRef]!;
            } else if (tankRef != null) {
              final routed = refRouter.indexFor(tankRef, pressure);
              if (routed == null) {
                _logger.debug(
                  'UDDF import: ${tanks.length} tank records but more '
                  'unique unmatched tank refs; dropping ref "$tankRef" from '
                  'import.',
                );
                continue;
              }
              tankIdx = routed;
            } else {
              // Default to primary tank (index 0) when no ref attribute
              tankIdx = 0;
            }

            if (pendingSwitchMix != null) {
              UddfImportParsers.assignGasMixToTankIfMissing(
                tanks: tanks,
                tankIndex: tankIdx,
                gasMix: pendingSwitchMix,
              );
              pendingSwitchMix = null;
            }

            allTankPressures.add({'pressure': pressure, 'tankIndex': tankIdx});
          }
        }

        // Store all tank pressures for visualization and analysis
        if (allTankPressures.isNotEmpty) {
          point['allTankPressures'] = allTankPressures;
        }

        // Get heart rate
        final heartRateText = UddfImportParsers.getElementText(
          waypoint,
          'heartrate',
        );
        if (heartRateText != null) {
          point['heartRate'] = UddfImportParsers.parseUddfInt(heartRateText);
        }

        final cnsText = UddfImportParsers.getElementText(waypoint, 'cns');
        final cnsReading = cnsText == null
            ? null
            : parseUddfCnsReading(cnsText);
        if (cnsReading != null) {
          final cns = uddfCnsPercent(cnsReading, cnsPercentPerUnit);
          point['cns'] = cns;
          lastWaypointCns = cns;
        }

        final otuText = UddfImportParsers.getElementText(waypoint, 'otu');
        if (otuText != null) {
          final otu = double.tryParse(otuText);
          if (otu != null) {
            lastWaypointOtu = otu;
          }
        }

        // Oxygen data. The spec elements are <setpo2> (setpoint),
        // <calculatedpo2> (a single aggregate ppO2) and <measuredpo2 ref>
        // (one per cell). <setpoint> and bare <ppo2> are the non-standard
        // names our own exporter writes, kept so our files round-trip.
        final setpoint =
            UddfImportParsers.parsePartialPressureBar(
              UddfImportParsers.getElementText(waypoint, 'setpo2'),
            ) ??
            UddfImportParsers.parsePartialPressureBar(
              UddfImportParsers.getElementText(waypoint, 'setpoint'),
            );
        if (setpoint != null) {
          point['setpoint'] = setpoint;
        }

        // A <measuredpo2> or <ppo2> without a ref names no cell, so it is an
        // aggregate loop value rather than a per-cell reading.
        final bareLoopPpO2 =
            [
              ...waypoint.findElements('measuredpo2'),
              ...waypoint.findElements('ppo2'),
            ].where((element) {
              final ref = element.getAttribute('ref')?.trim();
              return ref == null || ref.isEmpty;
            }).firstOrNull;
        final ppO2 =
            UddfImportParsers.parsePartialPressureBar(
              UddfImportParsers.getElementText(waypoint, 'calculatedpo2'),
            ) ??
            UddfImportParsers.parsePartialPressureBar(bareLoopPpO2?.innerText);
        if (ppO2 != null) {
          point['ppO2'] = ppO2;
        }

        final sensorReadings = UddfImportParsers.parseO2SensorReadings(
          waypoint,
          o2SensorOrder,
        );
        sensorReadings.forEach((index, value) {
          point['o2Sensor${index + 1}'] = value;
        });
        UddfImportParsers.parseO2SensorMillivolts(
          waypoint,
          o2SensorOrder,
        ).forEach((index, value) {
          point['o2SensorMv${index + 1}'] = value;
        });

        // Shearwater and other computers mark the circuit per sample rather
        // than on the dive. A dive that runs closed circuit for any part of
        // it is a rebreather dive; bailout segments switch the samples to
        // open circuit without changing that.
        final waypointMode = UddfImportParsers.parseDiveModeIn(waypoint);
        if (waypointMode != null && waypointMode != enums.DiveMode.oc) {
          waypointDiveMode = waypointMode;
        }

        final ndlText = UddfImportParsers.getElementText(
          waypoint,
          'nodecotime',
        );
        if (ndlText != null) {
          point['ndl'] = UddfImportParsers.parseUddfInt(ndlText);
        }

        // Shearwater Cloud and Subsurface write the computer's GF99 on each
        // waypoint. Only set when present, so a sample without one carries
        // no key rather than a null.
        final gf99 = parseUddfGradientFactorPercent(
          UddfImportParsers.getElementText(waypoint, 'gradientfactor'),
        );
        if (gf99 != null) {
          point['gf99'] = gf99;
        }

        final decoStop = waypoint.findElements('decostop').firstOrNull;
        if (decoStop != null) {
          final kind = decoStop.getAttribute('kind')?.trim().toLowerCase();
          // UDDF 3.2.x specifies `safety` / `mandatory`; some exporters emit
          // `safetystop` / `decostop`. Accept both spellings and only warn for
          // a genuinely unknown kind (otherwise a spec-valid `mandatory` file
          // logs a warning on every in-deco waypoint).
          const safetyKinds = {'safety', 'safetystop'};
          const decoKinds = {'mandatory', 'decostop'};
          if (kind != null &&
              kind.isNotEmpty &&
              !safetyKinds.contains(kind) &&
              !decoKinds.contains(kind)) {
            _logger.warning(
              'UDDF import: unsupported decostop kind "$kind"; '
              'mapping to decoType=2 because the sample still indicates a deco stop.',
            );
          }
          final isSafetyStop = safetyKinds.contains(kind);
          point['decoType'] = isSafetyStop ? 1 : 2;

          // Map the computer's stop depth to the sample ceiling. UDDF is SI, so
          // `decodepth` is metres and needs no conversion. Unlike Subsurface's
          // delta-encoded stopdepth, `<decostop>` is present on every in-stop
          // waypoint, so there is nothing to carry forward: a waypoint with no
          // decostop is simply no obligation (null ceiling). A non-positive
          // depth is treated as no stop. A safety stop is not an obligation
          // either, so its depth is no ceiling (#2550).
          final decoDepth = double.tryParse(
            decoStop.getAttribute('decodepth') ?? '',
          );
          if (!isSafetyStop && decoDepth != null && decoDepth > 0) {
            point['ceiling'] = decoDepth;
          }
        }

        // UDDF exposes both remainingbottomtime and remainingo2time.
        // Prefer remainingbottomtime because it is the closest semantic match
        // to the app's sample-level RBT field. Fall back to remainingo2time
        // only when remainingbottomtime is absent.
        final remainingBottomTimeText = UddfImportParsers.getElementText(
          waypoint,
          'remainingbottomtime',
        );
        final remainingO2TimeText = UddfImportParsers.getElementText(
          waypoint,
          'remainingo2time',
        );
        final rbtText = remainingBottomTimeText ?? remainingO2TimeText;
        if (rbtText != null) {
          point['rbt'] = UddfImportParsers.parseUddfInt(rbtText);
        }

        if (point.containsKey('timestamp') && point.containsKey('depth')) {
          profile.add(point);
        }
      }

      // Waypoints carry a temperature only when it changed, so each reading
      // holds until the next one (issue #5585).
      if (profile.isNotEmpty) {
        _holdProfileTemperatures(profile);
      }

      if (profile.isNotEmpty) {
        diveData['profile'] = profile;
      }
      refRouter.writeSlots();
      // Only fills the gap: an explicit dive-level mode always wins.
      if (waypointDiveMode != null && diveData['diveMode'] == null) {
        diveData['diveMode'] = waypointDiveMode;
      }
      if (lastWaypointCns != null) {
        diveData['cnsEnd'] = lastWaypointCns;
      }
      if (lastWaypointOtu != null) {
        diveData['otu'] = lastWaypointOtu;
      }
      // Use gas mix from samples if no tank data was found
      if (currentMix != null && !diveData.containsKey('tanks')) {
        diveData['gasMix'] = currentMix;
      }

      // Merge waypoint-level gas switches with any entries emitted earlier
      // from the top-level <gasswitches> section, deduping on
      // timestamp+gasMixRef+tankRef so both paths feed one consumer.
      if (waypointGasSwitches.isNotEmpty) {
        final existing =
            (diveData['gasSwitches'] as List<Map<String, dynamic>>?) ??
            const <Map<String, dynamic>>[];
        final seen = <String>{};
        final merged = <Map<String, dynamic>>[];
        for (final gs in [...existing, ...waypointGasSwitches]) {
          final key = '${gs['timestamp']}|${gs['gasMixRef']}|${gs['tankRef']}';
          if (seen.add(key)) {
            merged.add(gs);
          }
        }
        diveData['gasSwitches'] = merged;
      }

      // Materialize every gas mix that was actually breathed (referenced by a
      // waypoint <switchmix>) as a tank. Shearwater Cloud exports carry no
      // <link> from <tankdata> to <mix>, so without this the deco/stage gases
      // never surface and the importer cannot resolve the emitted gas
      // switches back to a tank row (it drops them silently).
      for (final gs in waypointGasSwitches) {
        final mixRef = gs['gasMixRef'] as String?;
        if (mixRef == null) continue;
        final mix = gasMixes[mixRef];
        if (mix == null) continue;
        if (tanks.any((t) => t['uddfGasMixRef'] == mixRef)) continue;

        // Claim an existing unlinked tank carrying the same mix (e.g. the
        // transmitter tank that had the initial switch mix assigned), then
        // one with no mix at all, before appending a gas-only tank.
        final sameMix = tanks.firstWhere(
          (t) => t['uddfGasMixRef'] == null && t['gasMix'] == mix,
          orElse: () => const <String, dynamic>{},
        );
        if (sameMix.isNotEmpty) {
          sameMix['uddfGasMixRef'] = mixRef;
          continue;
        }
        final noMix = tanks.firstWhere(
          (t) => t['uddfGasMixRef'] == null && t['gasMix'] == null,
          orElse: () => const <String, dynamic>{},
        );
        if (noMix.isNotEmpty) {
          noMix['gasMix'] = mix;
          noMix['uddfGasMixRef'] = mixRef;
          continue;
        }
        tanks.add(<String, dynamic>{'gasMix': mix, 'uddfGasMixRef': mixRef});
      }
      if (tanks.isNotEmpty) {
        diveData['tanks'] = tanks;
      }
    }

    // Parse information after dive
    final afterElement = diveElement
        .findElements('informationafterdive')
        .firstOrNull;
    if (afterElement != null) {
      final maxDepthText = UddfImportParsers.getElementText(
        afterElement,
        'greatestdepth',
      );
      if (maxDepthText != null) {
        diveData['maxDepth'] = double.tryParse(maxDepthText);
      }

      final avgDepthText = UddfImportParsers.getElementText(
        afterElement,
        'averagedepth',
      );
      if (avgDepthText != null) {
        diveData['avgDepth'] = double.tryParse(avgDepthText);
      }

      // UDDF diveduration is total dive time (runtime), not bottom time.
      final durations = UddfDiveDurations.read(afterElement);
      if (durations.runtime case final runtime?) {
        diveData['runtime'] = runtime;
      }
      if (durations.bottomTime case final bottomTime?) {
        diveData['bottomTime'] = bottomTime;
      }

      final waterTempText = UddfImportParsers.getElementText(
        afterElement,
        'lowesttemperature',
      );
      if (waterTempText != null) {
        final kelvin = double.tryParse(waterTempText);
        if (kelvin != null) {
          final celsius = kelvin - 273.15;
          // Validate reasonable water temperature range (-2C to 40C)
          if (celsius >= -2 && celsius <= 40) {
            diveData['waterTemp'] = celsius;
          }
        }
      }

      // Fallback: extract water temp from profile if not found in lowesttemperature
      // Some dive log software (like Subsurface) only stores temp in waypoints
      if (!diveData.containsKey('waterTemp')) {
        final profile = diveData['profile'] as List<Map<String, dynamic>>?;
        if (profile != null && profile.isNotEmpty) {
          // Find the lowest temperature in the profile (water temp at depth)
          double? minTemp;
          for (final point in profile) {
            final temp = point['temperature'] as double?;
            // Validate reasonable water temperature range (-2C to 40C)
            if (temp != null &&
                temp >= -2 &&
                temp <= 40 &&
                (minTemp == null || temp < minTemp)) {
              minTemp = temp;
            }
          }
          if (minTemp != null) {
            diveData['waterTemp'] = minTemp;
          }
        }
      }

      final visibilityText = UddfImportParsers.getElementText(
        afterElement,
        'visibility',
      );
      if (visibilityText != null) {
        // UDDF carries visibility as a distance in meters. Keep the measured
        // value rather than collapsing it into a bucket (see v144).
        final meters = double.tryParse(visibilityText);
        if (meters != null && meters > 0) {
          diveData['visibilityMeters'] = meters;
        }
      }

      // Parse rating. UDDF rates on 1 to 10, which Diving Log writes with 0
      // for an unrated dive; Submersion's own files have always written the
      // 1 to 5 star count (issue #4415).
      final ratingElement = afterElement.findElements('rating').firstOrNull;
      if (ratingElement != null) {
        final ratingValue = UddfImportParsers.parseUddfInt(
          UddfImportParsers.getElementText(ratingElement, 'ratingvalue'),
        );
        final stars = UddfImportParsers.writtenBySubmersion(diveElement)
            ? DiveRatingScale.normalize(ratingValue)
            : DiveRatingScale.fromUddf(ratingValue);
        if (stars != null) diveData['rating'] = stars;
      }

      // Parse notes (try nested <para> first, then direct text content)
      final notesElement = afterElement.findElements('notes').firstOrNull;
      if (notesElement != null) {
        final para = UddfImportParsers.getElementText(notesElement, 'para');
        if (para != null) {
          diveData['notes'] = para;
        } else {
          // Fallback: read direct text content if no <para> child
          final directText = notesElement.innerText.trim();
          if (directText.isNotEmpty) {
            diveData['notes'] = directText;
          }
        }
      }

      // Parse buddy from informationafterdive (backup if not found in links)
      if (buddyNames.isEmpty) {
        final buddyElement = afterElement.findElements('buddy').firstOrNull;
        if (buddyElement != null) {
          final personalElement = buddyElement
              .findElements('personal')
              .firstOrNull;
          if (personalElement != null) {
            final firstName = UddfImportParsers.getElementText(
              personalElement,
              'firstname',
            );
            final lastName = UddfImportParsers.getElementText(
              personalElement,
              'lastname',
            );
            final buddyName = [
              firstName,
              lastName,
            ].whereType<String>().where((s) => s.isNotEmpty).join(' ').trim();
            if (buddyName.isNotEmpty) {
              buddyNames.add(buddyName);
            }
          }
        }
      }
    }

    // Final fallback: extract water temp from profile if still not set
    // This handles cases where there's no informationafterdive element
    if (!diveData.containsKey('waterTemp')) {
      final profile = diveData['profile'] as List<Map<String, dynamic>>?;
      if (profile != null && profile.isNotEmpty) {
        double? minTemp;
        for (final point in profile) {
          final temp = point['temperature'] as double?;
          // Validate reasonable water temperature range (-2C to 40C)
          if (temp != null &&
              temp >= -2 &&
              temp <= 40 &&
              (minTemp == null || temp < minTemp)) {
            minTemp = temp;
          }
        }
        if (minTemp != null) {
          diveData['waterTemp'] = minTemp;
        }
      }
    }

    // Set buddy names (join multiple buddies with comma)
    if (buddyNames.isNotEmpty) {
      diveData['buddy'] = buddyNames.join(', ');
    }

    return diveData;
  }

  /// Fills the profile points that carry no temperature.
  ///
  /// Dive computers delta-encode temperature: a waypoint has a reading only
  /// when it changed, and the value holds until the next one (the Subsurface
  /// UDDF export keeps that shape). So each point takes the last reading
  /// before it, as the Subsurface XML import does (issue #3055). Interpolating
  /// instead turned "36 C for ten minutes, then 35 C" into a ten-minute ramp
  /// (issue #5585). The points before the first reading take that reading.
  ///
  /// This is done in-place on the profile list.
  void _holdProfileTemperatures(List<Map<String, dynamic>> profile) {
    final firstReading = profile
        .map((point) => point['temperature'] as double?)
        .firstWhere((temp) => temp != null, orElse: () => null);
    if (firstReading == null) return;

    var held = firstReading;
    for (final point in profile) {
      final temp = point['temperature'] as double?;
      if (temp != null) {
        held = temp;
      } else {
        point['temperature'] = held;
      }
    }
  }

  /// Maps a UDDF dive type string to a dive type id.
  ///
  /// Delegates to the shared [mapDiveType] ladder, so this importer and the
  /// CSV one cannot drift apart again (issue #2203).
  String _parseDiveType(String value) => mapDiveType(value);

  /// UDDF 3.2 standard equipment child elements that appear under
  /// `<diver><owner><equipment>`. Each element represents one gear item and
  /// maps to a human-readable type plus the matching [enums.EquipmentType].
  static const Map<String, ({String label, enums.EquipmentType type})>
  _standardGearTags = {
    'variouspieces': (label: 'Accessory', type: enums.EquipmentType.other),
    'suit': (label: 'Suit', type: enums.EquipmentType.wetsuit),
    'divecomputer': (
      label: 'Dive Computer',
      type: enums.EquipmentType.computer,
    ),
    'regulator': (label: 'Regulator', type: enums.EquipmentType.regulator),
    'bcd': (label: 'BCD', type: enums.EquipmentType.bcd),
    'boots': (label: 'Boots', type: enums.EquipmentType.boots),
    'fins': (label: 'Fins', type: enums.EquipmentType.fins),
    'compass': (label: 'Compass', type: enums.EquipmentType.compass),
    'knife': (label: 'Knife', type: enums.EquipmentType.knife),
    'tankrelatedequipment': (label: 'Tank', type: enums.EquipmentType.tank),
    // A cylinder the diver owns, as DiveMate lists them (#5438).
    'tank': (label: 'Tank', type: enums.EquipmentType.tank),
  };

  /// Scans the standard UDDF location (`<diver><owner><equipment>`) for
  /// gear entries and appends them to [equipment]. Dedupes by the `id`
  /// attribute against anything already collected.
  void _collectStandardEquipment(
    XmlElement uddfElement,
    List<Map<String, dynamic>> equipment,
  ) {
    final existingGearUuids = <String>{
      for (final e in equipment)
        if (e['sourceUuid'] is String) e['sourceUuid'] as String,
    };
    for (final diverEl in uddfElement.findElements('diver')) {
      for (final ownerEl in diverEl.findElements('owner')) {
        final equipContainer = ownerEl.findElements('equipment').firstOrNull;
        if (equipContainer == null) continue;
        for (final entry in _standardGearTags.entries) {
          final tagName = entry.key;
          final tagMeta = entry.value;
          for (final itemEl in equipContainer.findElements(tagName)) {
            final id = itemEl.getAttribute('id');
            if (id != null && existingGearUuids.contains(id)) continue;
            final itemData = _parseStandardEquipmentItem(
              itemEl,
              tagName: tagName,
              label: tagMeta.label,
              type: tagMeta.type,
            );
            if (itemData.isEmpty) continue;
            equipment.add(itemData);
            if (id != null && id.isNotEmpty) existingGearUuids.add(id);
          }
        }
      }
    }
  }

  /// Parses a single UDDF standard equipment element (e.g. `<divecomputer>`,
  /// `<variouspieces>`, `<suit>`) into a map with the same key conventions
  /// used by the Submersion-extension path (`parseEquipmentItem`), plus a
  /// `sourceUuid` carrying the element's `id` attribute.
  Map<String, dynamic> _parseStandardEquipmentItem(
    XmlElement itemElement, {
    required String tagName,
    required String label,
    required enums.EquipmentType type,
  }) {
    final item = <String, dynamic>{};
    final id = itemElement.getAttribute('id');
    if (id != null && id.isNotEmpty) {
      item['sourceUuid'] = id;
      item['uddfId'] = id;
    }

    final name = UddfImportParsers.getElementText(itemElement, 'name');
    if (name != null && name.isNotEmpty) {
      item['name'] = name;
    }

    // UDDF wraps manufacturer in a nested element with its own <name> child.
    final manufacturerEl = itemElement.findElements('manufacturer').firstOrNull;
    String? manufacturer;
    if (manufacturerEl != null) {
      manufacturer = UddfImportParsers.getElementText(manufacturerEl, 'name');
    }
    manufacturer ??= UddfImportParsers.getElementText(
      itemElement,
      'manufacturer',
    );
    if (manufacturer != null && manufacturer.isNotEmpty) {
      item['manufacturer'] = manufacturer;
      // Also store under 'brand' so the downstream duplicate checker and
      // entity importer (which read 'brand') find the same value.
      item['brand'] = manufacturer;
    }

    final model = UddfImportParsers.getElementText(itemElement, 'model');
    if (model != null && model.isNotEmpty) {
      item['model'] = model;
    }

    final serial = UddfImportParsers.getElementText(
      itemElement,
      'serialnumber',
    );
    if (serial != null && serial.isNotEmpty) {
      item['serial'] = serial;
      item['serialNumber'] = serial;
    }

    // Narrow the suit type for wet-suit vs dry-suit when the sub-element
    // is present; defaults to wetsuit.
    if (tagName == 'suit') {
      final suitType = UddfImportParsers.getElementText(
        itemElement,
        'suittype',
      );
      if (suitType != null && suitType.toLowerCase().contains('dry')) {
        item['type'] = enums.EquipmentType.drysuit;
      } else {
        item['type'] = type;
      }
    } else {
      item['type'] = type;
    }
    item['typeLabel'] = label;

    final purchase = itemElement.findElements('purchase').firstOrNull;
    if (purchase != null) {
      final dateText =
          UddfImportParsers.getElementText(purchase, 'date') ??
          UddfImportParsers.getElementText(purchase, 'datetime');
      if (dateText != null) {
        final parsed = DateTime.tryParse(dateText);
        if (parsed != null) {
          item['purchaseDate'] = parsed;
        }
      }
      final price = UddfImportParsers.getElementText(purchase, 'price');
      if (price != null) {
        item['purchasePrice'] = double.tryParse(price);
      }
      // UDDF names it on the price itself; some programs write an element.
      final onPrice = purchase
          .findElements('price')
          .firstOrNull
          ?.getAttribute('currency')
          ?.trim();
      final currency = onPrice != null && onPrice.isNotEmpty
          ? onPrice
          : UddfImportParsers.getElementText(purchase, 'currency');
      if (currency != null && currency.isNotEmpty) {
        item['purchaseCurrency'] = currency;
      }
      // Equipment has no shop column; the importer files the seller under
      // the `retailer` attribute, as the Diving Log mapper does.
      final shop = UddfImportParsers.getElementText(purchase, 'shop');
      if (shop != null && shop.isNotEmpty) {
        item['attributes'] = [
          {'key': EquipmentAttrKeys.retailer, 'valueText': shop},
        ];
      }
    } else {
      final purchaseDateText = UddfImportParsers.getElementText(
        itemElement,
        'purchasedate',
      );
      if (purchaseDateText != null) {
        final parsed = DateTime.tryParse(purchaseDateText);
        if (parsed != null) {
          item['purchaseDate'] = parsed;
        }
      }
    }

    final notes = UddfImportParsers.getElementText(itemElement, 'notes');
    if (notes != null && notes.isNotEmpty) {
      item['notes'] = notes;
    }

    return item;
  }
}
