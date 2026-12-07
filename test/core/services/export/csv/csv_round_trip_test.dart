import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart' show EquipmentCompanion;
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_dives_writer.dart';
import 'package:submersion/core/services/export/csv/csv_equipment_writer.dart';
import 'package:submersion/core/services/export/csv/csv_fills_writer.dart';
import 'package:submersion/core/services/export/csv/csv_sites_writer.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_fill_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/import_wizard/data/adapters/universal_adapter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';
import 'package:submersion/features/universal_import/data/services/format_detector.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';

import '../../../../helpers/test_database.dart';
import '../uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;
import 'csv_dives_writer_test.dart' show imperial;
import 'csv_test_fixtures.dart';

const _metricDiver = AppSettings(
  dateFormat: DateFormatPreference.ddmmyyyy,
  timeFormat: TimeFormat.twentyFourHour,
);

/// Issue #1813 acceptance: a CSV exported in either mode, by an imperial or
/// a metric diver, re-imports with the same stored values, within the
/// precision the file wrote.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final cases = <String, CsvExportUnits>{
    'Metric mode': CsvExportUnits.metric,
    'My units, imperial diver': CsvExportUnits.fromSettings(imperial),
    'My units, metric diver': CsvExportUnits.fromSettings(_metricDiver),
  };

  Future<String> importCsv(String csv, ImportFormat expected) async {
    final bytes = Uint8List.fromList(utf8.encode(csv));
    expect(const FormatDetector().detect(bytes).format, expected);
    final payload = await parserForFormat(expected).parse(bytes);
    expect(payload.warnings, isEmpty);
    final data = UniversalAdapter.payloadToUddfResult(payload);
    final diverId = await createTestDiver();
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: diverId,
      retainSourceDiveNumbers: true,
    );
    return diverId;
  }

  void near(double? got, double? want, double tolerance, String what) {
    if (want == null) {
      expect(got, isNull, reason: what);
      return;
    }
    expect(got, isNotNull, reason: what);
    expect(got!, closeTo(want, tolerance), reason: what);
  }

  for (final MapEntry(key: label, value: units) in cases.entries) {
    group(label, () {
      test('sites come back', () async {
        final diverId = await importCsv(
          CsvSitesWriter(units).write(goldenSites()),
          ImportFormat.submersionSitesCsv,
        );
        final sites = await SiteRepository().getAllSites(diverId: diverId);
        final blue = sites.firstWhere((s) => s.name == 'Blue Hole');
        expect(blue.country, goldenSite.country);
        expect(blue.region, goldenSite.region);
        expect(blue.location!.latitude, goldenSite.location!.latitude);
        expect(blue.location!.longitude, goldenSite.location!.longitude);
        near(blue.maxDepth, goldenSite.maxDepth, 0.06, 'maxDepth');
        expect(blue.waterType, goldenSite.waterType);
        expect(blue.entryMethods, goldenSite.entryMethods);
        expect(blue.rating, goldenSite.rating);
        expect(blue.description, goldenSite.description);
        expect(blue.notes, goldenSite.notes);
        // Issue #2201: every remaining site field the writer used to drop.
        near(blue.minDepth, goldenSite.minDepth, 0.06, 'minDepth');
        expect(blue.difficulty, goldenSite.difficulty);
        near(blue.altitude, goldenSite.altitude, 0.6, 'altitude');
        expect(blue.city, goldenSite.city);
        expect(blue.island, goldenSite.island);
        expect(blue.bodyOfWater, goldenSite.bodyOfWater);
        expect(blue.hazards, goldenSite.hazards);
        expect(blue.accessNotes, goldenSite.accessNotes);
        expect(blue.mooringNumber, goldenSite.mooringNumber);
        expect(blue.parkingInfo, goldenSite.parkingInfo);
        // Issue #5073: contact details and opening hours.
        expect(blue.address, goldenSite.address);
        expect(blue.phone, goldenSite.phone);
        expect(blue.email, goldenSite.email);
        expect(blue.website, goldenSite.website);
        expect(blue.openingHours, goldenSite.openingHours);
        expect(blue.exitMethods, goldenSite.exitMethods);
        expect(sites.map((s) => s.name), contains('House Reef'));
      });

      test('equipment comes back', () async {
        final diverId = await importCsv(
          CsvEquipmentWriter(
            units,
          ).write(roundTripEquipment(), componentNames: goldenComponentNames()),
          ImportFormat.submersionEquipmentCsv,
        );
        final stored = {
          for (final e in await EquipmentRepository().getAllEquipment(
            diverId: diverId,
          ))
            e.name: e,
        };
        for (final original in roundTripEquipment()) {
          final back = stored[original.name]!;
          final what = original.name;
          expect(back.type, original.type, reason: what);
          expect(back.brand, original.brand, reason: what);
          expect(back.model, original.model, reason: what);
          expect(back.serialNumber, original.serialNumber, reason: what);
          expect(back.isActive, original.isActive, reason: what);
          expect(back.purchaseDate, original.purchaseDate, reason: what);
          expect(back.lastServiceDate, original.lastServiceDate, reason: what);
          expect(
            back.serviceIntervalDays,
            original.serviceIntervalDays,
            reason: what,
          );
          expect(back.notes, original.notes);
          for (final attr in original.attributes) {
            final match = back.attributes
                .where((a) => a.key == attr.key && a.isCustom == attr.isCustom)
                .single;
            final attrWhat = '$what ${attr.key}';
            expect(match.valueText, attr.valueText, reason: attrWhat);
            near(
              match.valueNum,
              attr.valueNum,
              (attr.valueNum ?? 0).abs() * 0.01,
              attrWhat,
            );
          }
        }
        final parts = await EquipmentComponentRepository().getComponents(
          stored['Primary reg']!.id,
        );
        expect(parts.map((p) => p.componentEquipmentId), [
          stored['Mk25']!.id,
          stored['Long hose']!.id,
        ]);
      });

      test('swell heights and ranges come back (issue #5197)', () async {
        final dives = [
          Dive(
            id: 'swell-height',
            diveNumber: 31,
            dateTime: DateTime.utc(2026, 4, 1, 9),
            swellHeight: 0.8,
          ),
          Dive(
            id: 'swell-medium',
            diveNumber: 32,
            dateTime: DateTime.utc(2026, 4, 2, 9),
            swellMinMeters: 0.5,
            swellMaxMeters: 1.25,
          ),
          Dive(
            id: 'swell-high',
            diveNumber: 33,
            dateTime: DateTime.utc(2026, 4, 3, 9),
            swellMinMeters: 1.25,
          ),
          // A hand-edited inverted range imports as no range.
          Dive(
            id: 'swell-inverted',
            diveNumber: 34,
            dateTime: DateTime.utc(2026, 4, 4, 9),
            swellMinMeters: 1.25,
            swellMaxMeters: 0.5,
          ),
        ];
        await importCsv(
          CsvDivesWriter(units).write(dives),
          ImportFormat.submersionDivesCsv,
        );
        final repo = DiveRepository();
        Future<Dive> back(int number) async {
          final all = await repo.getAllDives();
          final summary = all.firstWhere((d) => d.diveNumber == number);
          return (await repo.getDiveById(summary.id))!;
        }

        final measured = await back(31);
        // A height is written at one decimal in the export unit, so in feet
        // it comes back to that precision (2.6 ft); a range end is exact.
        expect(measured.swellHeight, closeTo(0.8, 0.02));
        expect(measured.swellRange, isNull);
        expect(
          (await back(32)).swellRange,
          const VisibilityRange(minM: 0.5, maxM: 1.25),
        );
        expect((await back(33)).swellRange, const VisibilityRange(minM: 1.25));
        expect((await back(34)).swellRange, isNull);
      });

      test('visibility ranges come back (issue #3226)', () async {
        final dives = [
          Dive(
            id: 'range-closed',
            diveNumber: 21,
            dateTime: DateTime.utc(2026, 3, 1, 9),
            visibilityMinMeters: 6,
            visibilityMaxMeters: 12,
          ),
          Dive(
            id: 'range-open',
            diveNumber: 22,
            dateTime: DateTime.utc(2026, 3, 2, 9),
            visibilityMinMeters: 12,
          ),
          // A custom-scale band edge in feet (15 ft and 30 ft).
          Dive(
            id: 'range-custom',
            diveNumber: 24,
            dateTime: DateTime.utc(2026, 3, 4, 9),
            visibilityMinMeters: 4.572,
            visibilityMaxMeters: 9.144,
          ),
          // A custom edge entered as one decimal in feet (8.2 ft is
          // 2.49936 m): sub-millimetre, and still exact (Copilot review).
          Dive(
            id: 'range-sub-mm',
            diveNumber: 25,
            dateTime: DateTime.utc(2026, 3, 5, 9),
            visibilityMinMeters: 2.49936,
          ),
          // A hand-edited inverted range imports as no range.
          Dive(
            id: 'range-inverted',
            diveNumber: 23,
            dateTime: DateTime.utc(2026, 3, 3, 9),
            visibilityMinMeters: 12,
            visibilityMaxMeters: 6,
          ),
        ];
        await importCsv(
          CsvDivesWriter(units).write(dives),
          ImportFormat.submersionDivesCsv,
        );
        final repo = DiveRepository();
        Future<Dive> back(int number) async {
          final all = await repo.getAllDives();
          final summary = all.firstWhere((d) => d.diveNumber == number);
          return (await repo.getDiveById(summary.id))!;
        }

        // Exact, not near: a band edge that drifts by rounding (6-12 m
        // written as 19.7-39.4 ft comes back as 6.005-12.009 m) leaves its
        // band and loses its adjective, chip and Insights bin (review #2).
        final closed = await back(21);
        expect(closed.visibilityMeters, isNull);
        expect(
          closed.visibilityRange,
          const VisibilityRange(minM: 6, maxM: 12),
        );
        expect(
          VisibilityScale.coldWater.bandForRange(closed.visibilityRange!),
          VisibilityBand.good,
        );
        final open = await back(22);
        expect(open.visibilityRange, const VisibilityRange(minM: 12));
        expect(
          (await back(24)).visibilityRange,
          const VisibilityRange(minM: 4.572, maxM: 9.144),
        );
        expect(
          (await back(25)).visibilityRange,
          const VisibilityRange(minM: 2.49936),
        );
        expect((await back(23)).visibilityRange, isNull);
      });

      test('dives come back', () async {
        await importCsv(
          CsvDivesWriter(units).write(goldenDives()),
          ImportFormat.submersionDivesCsv,
        );
        final repo = DiveRepository();
        final all = await repo.getAllDives();
        expect(all, hasLength(2));
        for (final original in goldenDives()) {
          final summary = all.firstWhere(
            (d) => d.diveNumber == original.diveNumber,
          );
          final back = (await repo.getDiveById(summary.id))!;
          expect(back.dateTime, original.dateTime);
          expect(back.name, original.name);
          expect(back.bottomTime, original.bottomTime);
          expect(back.runtime, original.runtime ?? original.bottomTime);
          expect(back.diveTypeIds.toSet(), original.diveTypeIds.toSet());
          expect(back.buddy, original.buddy);
          expect(back.diveMaster, original.diveMaster);
          expect(back.rating, original.rating);
          expect(back.notes, original.notes);
          expect(back.visibility, original.visibility);
          expect(back.diveComputerModel, original.diveComputerModel);
          expect(back.diveComputerSerial, original.diveComputerSerial);
          expect(back.diveComputerFirmware, original.diveComputerFirmware);
          expect(back.windDirection, original.windDirection);
          expect(back.cloudCover, original.cloudCover);
          expect(back.precipitation, original.precipitation);
          expect(back.humidity, original.humidity);
          expect(back.weatherDescription, original.weatherDescription);
          expect(
            {for (final f in back.customFields) f.key: f.value},
            {for (final f in original.customFields) f.key: f.value},
          );
          near(back.maxDepth, original.maxDepth, 0.06, 'maxDepth');
          near(back.avgDepth, original.avgDepth, 0.06, 'avgDepth');
          near(back.waterTemp, original.waterTemp, 0.6, 'waterTemp');
          near(back.airTemp, original.airTemp, 0.6, 'airTemp');
          near(back.visibilityMeters, original.visibilityMeters, 0.06, 'vis');
          near(back.windSpeed, original.windSpeed, 0.06, 'windSpeed');
          if (original.tanks.isNotEmpty) {
            final want = original.tanks.first;
            final got = back.tanks.first;
            near(got.volume, want.volume, units.isMetric ? 0.5 : 0.06, 'vol');
            near(got.startPressure, want.startPressure, 0.06, 'start');
            near(got.endPressure, want.endPressure, 0.06, 'end');
            expect(got.gasMix.o2, want.gasMix.o2);
            expect(got.gasMix.he, want.gasMix.he);
            // Metric mode never wrote a working pressure.
            if (!units.isMetric) {
              near(got.workingPressure, want.workingPressure, 0.06, 'wp');
            }
          }
          if (original.site != null) {
            expect(back.site?.name, original.site!.name);
            expect(back.site?.region, original.site!.region);
            expect(back.site?.country, original.site!.country);
            expect(back.site?.city, original.site!.city);
          }
        }
      });

      test('fills come back', () async {
        final diverId = await importCsv(
          CsvFillsWriter(
            units,
          ).write(goldenFills(), equipmentById: goldenFillEquipment()),
          ImportFormat.submersionFillsCsv,
        );
        final stored = {
          for (final f in await CylinderFillRepository().getAllVisibleTo(
            diverId,
          ))
            f.id: f,
        };
        expect(
          stored.keys,
          unorderedEquals(goldenFills().map((f) => f.id)),
          reason: 'the fill id survives the round trip',
        );
        for (final original in goldenFills()) {
          final back = stored[original.id]!;
          final what = original.id;
          expect(back.passportId, original.passportId, reason: what);
          expect(back.diverId, diverId, reason: what);
          expect(
            back.equipmentId,
            isNull,
            reason: 'no cylinder of this diver carries the id',
          );
          expect(back.filledAt, original.filledAt, reason: what);
          expect(back.o2Percent, original.o2Percent, reason: what);
          expect(back.hePercent, original.hePercent, reason: what);
          // psi is written whole (0.5 psi is 0.034 bar); °F whole (0.28 °C).
          near(back.pressureBar, original.pressureBar, 0.06, 'pressure');
          near(back.temperatureC, original.temperatureC, 0.6, 'temperature');
          expect(back.analyzer, original.analyzer, reason: what);
          expect(back.stationName, original.stationName, reason: what);
          expect(back.source, original.source, reason: what);
          expect(back.notes, original.notes.replaceAll('\n', ' '));
        }
      });
    });
  }

  test('text that looks like a formula survives the round trip', () async {
    // The export neutralises = + - @ with a leading quote (CSV injection);
    // the importer must hand the diver back exactly what they typed.
    final site = goldenSite.copyWith(name: '=Reef', notes: '-deep wall');
    var diverId = await importCsv(
      CsvSitesWriter(CsvExportUnits.metric).write([site]),
      ImportFormat.submersionSitesCsv,
    );
    final storedSite = (await SiteRepository().getAllSites(
      diverId: diverId,
    )).single;
    expect(storedSite.name, '=Reef');
    expect(storedSite.notes, '-deep wall');

    await tearDownTestDatabase();
    await setUpTestDatabase();
    final item = goldenEquipment()[1].copyWith(
      name: '@Suit',
      serialNumber: '+42',
    );
    diverId = await importCsv(
      CsvEquipmentWriter(CsvExportUnits.metric).write([item]),
      ImportFormat.submersionEquipmentCsv,
    );
    final storedItem = (await EquipmentRepository().getAllEquipment(
      diverId: diverId,
    )).single;
    expect(storedItem.name, '@Suit');
    expect(storedItem.serialNumber, '+42');

    await tearDownTestDatabase();
    await setUpTestDatabase();
    final dive = goldenDives().first.copyWith(
      name: '=HYPERLINK("x")',
      buddy: '-Ana',
    );
    await importCsv(
      CsvDivesWriter(CsvExportUnits.metric).write([dive]),
      ImportFormat.submersionDivesCsv,
    );
    final stored = (await DiveRepository().getAllDives()).single;
    expect(stored.name, '=HYPERLINK("x")');
    expect(stored.buddy, '-Ana');
  });

  test('ambiguous list text and custom keys survive the round trip', () async {
    // Copilot review on #1847: a "; " inside a value or a part name, and a
    // custom attribute sharing a curated key, used to break on re-import.
    const part = EquipmentItem(
      id: 'p',
      name: 'Hose; long',
      type: EquipmentType.hose,
    );
    final suit = goldenEquipment()[1].copyWith(
      attributes: [
        ...goldenEquipment()[1].attributes,
        EquipmentAttribute.curated(
          equipmentId: 'e-suit',
          key: 'retailer',
          valueText: 'Shop; Two',
        ),
        const EquipmentAttribute(
          id: 'custom-size',
          equipmentId: 'e-suit',
          key: 'size',
          isCustom: true,
          valueText: 'XL',
        ),
      ],
    );
    const reg = EquipmentItem(
      id: 'r',
      name: 'Reg',
      type: EquipmentType.regulator,
    );
    final diverId = await importCsv(
      CsvEquipmentWriter(CsvExportUnits.metric).write(
        [part, suit, reg],
        componentNames: {
          'r': ['Hose; long'],
        },
      ),
      ImportFormat.submersionEquipmentCsv,
    );
    final stored = {
      for (final e in await EquipmentRepository().getAllEquipment(
        diverId: diverId,
      ))
        e.name: e,
    };
    expect(stored.keys, containsAll(['Hose; long', 'Suit', 'Reg']));
    final storedSuit = stored['Suit']!;
    expect(storedSuit.attrText('retailer'), 'Shop; Two');
    expect(storedSuit.size, 'L');
    expect(
      storedSuit.attributes
          .where((a) => a.isCustom && a.key == 'size')
          .single
          .valueText,
      'XL',
    );
    final parts = await EquipmentComponentRepository().getComponents(
      stored['Reg']!.id,
    );
    expect(parts.single.componentEquipmentId, stored['Hose; long']!.id);
  });
  test('a site feature survives the sites CSV (issue #2200)', () async {
    // Separators in the free text: the cell packs many features into one
    // column, so the escaping has to survive both of its delimiters.
    const bow = SiteFeature(
      id: 'f1',
      siteId: 'site-1',
      typeName: 'wreck',
      name: 'Bow; section',
      latitude: 17.316,
      longitude: -87.535,
      bearingDeg: 135,
      depthMeters: 18.5,
      notes: 'Swim-through | at the break',
    );
    const mooring = SiteFeature(
      id: 'f2',
      siteId: 'site-1',
      typeName: 'mooring',
      latitude: 17.32,
      longitude: -87.54,
    );

    final diverId = await importCsv(
      CsvSitesWriter(
        CsvExportUnits.metric,
        featuresBySite: const {
          'site-1': [bow, mooring],
        },
      ).write(goldenSites()),
      ImportFormat.submersionSitesCsv,
    );

    final sites = await SiteRepository().getAllSites(diverId: diverId);
    final blue = sites.firstWhere((s) => s.name == 'Blue Hole');
    final features = await SiteFeatureRepository().getFeaturesForSite(blue.id);
    expect(features.map((f) => f.typeName), ['wreck', 'mooring']);
    final restoredBow = features.first;
    expect(restoredBow.name, 'Bow; section');
    expect(restoredBow.notes, 'Swim-through | at the break');
    expect(restoredBow.latitude, closeTo(17.316, 0.000001));
    expect(restoredBow.longitude, closeTo(-87.535, 0.000001));
    expect(restoredBow.bearingDeg, closeTo(135, 0.001));
    expect(restoredBow.depthMeters, closeTo(18.5, 0.001));
    // The featureless site keeps an empty cell and gains nothing.
    final reef = sites.firstWhere((s) => s.name == 'House Reef');
    expect(await SiteFeatureRepository().getFeaturesForSite(reef.id), isEmpty);
  });
  test('site types and tags survive the sites CSV (issue #2201)', () async {
    final diverId = await importCsv(
      CsvSitesWriter(
        CsvExportUnits.metric,
        typeNamesBySite: const {
          'site-1': ['Wreck', 'Mine'],
        },
        tagNamesBySite: const {
          'site-1': ['To try', 'Night; dive'],
        },
      ).write(goldenSites()),
      ImportFormat.submersionSitesCsv,
    );

    final sites = await SiteRepository().getAllSites(diverId: diverId);
    final blue = sites.firstWhere((s) => s.name == 'Blue Hole');
    final classification = SiteClassificationRepository();

    // 'Wreck' is a built-in and must resolve to the built-in, not a copy.
    final types = await classification.getTypesForSite(blue.id);
    expect(types.map((t) => t.name), ['Wreck', 'Mine']);
    expect(types.first.isBuiltIn, isTrue);
    expect(types.last.isBuiltIn, isFalse, reason: 'Mine is created custom');

    final tags = await classification.getTagsForSite(blue.id);
    expect(tags.map((t) => t.name), unorderedEquals(['To try', 'Night; dive']));
    expect(tags.every((t) => t.appliesTo(TagScope.sites)), isTrue);
  });
  test(
    'a site type name repeated in one cell creates one custom type',
    () async {
      // Two spellings of one unknown name in the same cell. Each miss used to
      // create its own row, because the name list was read once before the
      // loop, leaving the site showing "Mine, Mine".
      final diverId = await importCsv(
        CsvSitesWriter(
          CsvExportUnits.metric,
          typeNamesBySite: const {
            'site-1': ['Mine', 'MINE', 'Mine'],
          },
        ).write(goldenSites()),
        ImportFormat.submersionSitesCsv,
      );

      final customs = [
        for (final t in await SiteTypeRepository().getAllSiteTypes(
          diverId: diverId,
        ))
          if (!t.isBuiltIn) t,
      ];
      expect(customs.map((t) => t.name), ['Mine']);

      final sites = await SiteRepository().getAllSites(diverId: diverId);
      final blue = sites.firstWhere((s) => s.name == 'Blue Hole');
      final linked = await SiteClassificationRepository().getTypesForSite(
        blue.id,
      );
      expect(linked.map((t) => t.name), ['Mine']);
    },
  );
  test('a site tag name repeated in one cell creates one tag', () async {
    // The sibling path: unlike the type lookup, getOrCreateTag re-queries
    // per name, so it never had the duplicate. Pinned so the two cannot
    // drift apart.
    final diverId = await importCsv(
      CsvSitesWriter(
        CsvExportUnits.metric,
        tagNamesBySite: const {
          'site-1': ['To try', 'To try'],
        },
      ).write(goldenSites()),
      ImportFormat.submersionSitesCsv,
    );

    final sites = await SiteRepository().getAllSites(diverId: diverId);
    final blue = sites.firstWhere((s) => s.name == 'Blue Hole');
    final tags = await SiteClassificationRepository().getTagsForSite(blue.id);
    expect(tags.map((t) => t.name), ['To try']);
  });

  group('fills CSV (cylinder passports phase 5)', () {
    Future<UddfEntityImportResult> importFills(
      String csv,
      String diverId,
    ) async {
      final bytes = Uint8List.fromList(utf8.encode(csv));
      final payload = await parserForFormat(
        ImportFormat.submersionFillsCsv,
      ).parse(bytes);
      final data = UniversalAdapter.payloadToUddfResult(payload);
      return UddfEntityImporter().import(
        data: data,
        selections: UddfImportSelections.selectAll(data),
        repositories: buildRepositories(),
        diverId: diverId,
      );
    }

    test('the same file imported twice adds nothing', () async {
      final csv = CsvFillsWriter(CsvExportUnits.metric).write(goldenFills());
      final diverId = await createTestDiver();
      expect((await importFills(csv, diverId)).fills, 2);
      expect((await importFills(csv, diverId)).fills, 0);
      expect(
        await CylinderFillRepository().getAllVisibleTo(diverId),
        hasLength(2),
      );
    });

    test('a fill deleted here stays deleted after a re-import', () async {
      final csv = CsvFillsWriter(CsvExportUnits.metric).write(goldenFills());
      final diverId = await createTestDiver();
      await importFills(csv, diverId);
      final gone = goldenFills().first.id;
      await CylinderFillRepository().delete(gone);
      expect((await importFills(csv, diverId)).fills, 0);
      expect(await CylinderFillRepository().getById(gone), isNull);
      expect(
        await CylinderFillRepository().getAllVisibleTo(diverId),
        hasLength(1),
      );
    });

    test('a fill links to the cylinder holding its passport id', () async {
      final diverId = await createTestDiver();
      final db = DatabaseService.instance.database;
      final t = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: 'tank-1',
              name: 'AL80',
              type: 'tank',
              createdAt: t,
              updatedAt: t,
              diverId: Value(diverId),
            ),
          );
      await CylinderPassportRepository().assignPassportId(
        equipmentId: 'tank-1',
        passportId: 'pp-al80',
        diverId: diverId,
      );

      await importFills(
        CsvFillsWriter(CsvExportUnits.metric).write(goldenFills()),
        diverId,
      );

      final fills = CylinderFillRepository();
      expect(
        (await fills.getById(goldenFills().first.id))!.equipmentId,
        'tank-1',
      );
      expect((await fills.getById(goldenFills()[1].id))!.equipmentId, isNull);
      // The passport page reads it through the gear link.
      expect(
        (await fills.getForCylinder(
          passportId: 'pp-al80',
          equipmentId: 'tank-1',
        )).map((f) => f.id),
        [goldenFills().first.id],
      );
    });

    test(
      'an unlinked fill is picked up when a cylinder gets its passport id',
      () async {
        final diverId = await createTestDiver();
        await importFills(
          CsvFillsWriter(CsvExportUnits.metric).write(goldenFills()),
          diverId,
        );
        final db = DatabaseService.instance.database;
        final t = DateTime.now().millisecondsSinceEpoch;
        await db
            .into(db.equipment)
            .insert(
              EquipmentCompanion.insert(
                id: 'tank-2',
                name: 'Stage',
                type: 'tank',
                createdAt: t,
                updatedAt: t,
                diverId: Value(diverId),
              ),
            );
        // Link an existing tag: assignPassportId relinks the fills under it.
        await CylinderPassportRepository().assignPassportId(
          equipmentId: 'tank-2',
          passportId: 'pp-foreign',
          diverId: diverId,
        );
        expect(
          (await CylinderFillRepository().getById(
            goldenFills()[1].id,
          ))!.equipmentId,
          'tank-2',
        );
      },
    );

    test('an equipment CSV and a fills CSV import together', () async {
      // The batch merger prefixes every uddfId with the file id; the fill
      // must still land under the id the file wrote.
      final equipmentCsv = CsvEquipmentWriter(
        CsvExportUnits.metric,
      ).write(goldenEquipment());
      final fillsCsv = CsvFillsWriter(
        CsvExportUnits.metric,
      ).write(goldenFills(), equipmentById: goldenFillEquipment());
      Future<ImportPayload> parse(String csv, ImportFormat format) =>
          parserForFormat(format).parse(Uint8List.fromList(utf8.encode(csv)));
      final merged = const PayloadMerger().merge([
        FilePayload(
          fileId: 'f0',
          fileName: 'equipment.csv',
          payload: await parse(
            equipmentCsv,
            ImportFormat.submersionEquipmentCsv,
          ),
        ),
        FilePayload(
          fileId: 'f1',
          fileName: 'fills.csv',
          payload: await parse(fillsCsv, ImportFormat.submersionFillsCsv),
        ),
      ]);
      expect(
        merged.entitiesOf(ImportEntityType.fills).first['uddfId'],
        'f1:${goldenFills().first.id}',
        reason: 'the merger namespaces uddfId like every entity',
      );

      final data = UniversalAdapter.payloadToUddfResult(merged);
      final diverId = await createTestDiver();
      final result = await UddfEntityImporter().import(
        data: data,
        selections: UddfImportSelections.selectAll(data),
        repositories: buildRepositories(),
        diverId: diverId,
      );
      expect(result.equipment, goldenEquipment().length);
      expect(result.fills, 2);
      final stored = await CylinderFillRepository().getAllVisibleTo(diverId);
      expect(
        stored.map((f) => f.id),
        unorderedEquals(goldenFills().map((f) => f.id)),
        reason: 'the stored id is the file\'s, not the namespaced one',
      );
      // The imported AL80 has no passport id (the equipment parser drops the
      // system attribute on purpose), so the fill stays unlinked.
      expect(stored.every((f) => f.equipmentId == null), isTrue);
    });
  });
}
