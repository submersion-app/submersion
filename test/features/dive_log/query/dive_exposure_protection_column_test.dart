import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/query/dive_cell_filter_options.dart';
import 'package:submersion/features/dive_log/query/dive_column_filters.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../helpers/test_database.dart';

/// Exposure protection as a dive table column and filter (#5144).
void main() {
  final l10n = AppLocalizationsEn();
  final base = Dive(id: 'd', dateTime: DateTime.utc(2026, 4, 1, 9));
  // A drysuit in the gear decides the suit over the dive's own pick.
  final suited = base.copyWith(
    exposureProtection: ExposureProtection.shorty,
    gear: looseGear(const [
      EquipmentItem(id: 'ds', name: 'Drysuit', type: EquipmentType.drysuit),
    ]),
  );

  group('the column', () {
    test('is an equipment field appended after every saved name', () {
      const field = DiveField.exposureProtection;
      // Appended after every saved name; only later columns follow it.
      expect(DiveField.values.skip(DiveField.values.indexOf(field) + 1), [
        DiveField.weatherConditions,
      ]);
      expect(field.category, DiveFieldCategory.equipment);
      expect(field.displayName, 'Exposure Protection');
      expect(field.shortLabel, 'Suit');
      expect(field.localizedDisplayName(l10n), 'Exposure Protection');
      expect(field.localizedShortLabel(l10n), 'Suit');
      expect(field.icon, Icons.checkroom);
      expect(field.defaultWidth, 160);
      expect(field.minWidth, 60);
      expect(field.sortable, isTrue);
      expect(diveFieldFromName('exposureProtection'), field);
    });

    test('shows the suit worn, or nothing when none was recorded', () {
      const field = DiveField.exposureProtection;
      final worn = base.copyWith(
        exposureProtection: ExposureProtection.semiDry,
      );
      expect(field.extractFromDive(worn), 'Semi-dry');
      expect(field.extractFromDive(base), isNull);
    });

    test('shows the suit in the gear over the dive\'s own pick', () {
      expect(DiveField.exposureProtection.extractFromDive(suited), 'Drysuit');
    });
  });

  group('the column filter', () {
    test('filters on the exposureProtection enum field', () {
      final filter = kDiveColumnFilters[DiveField.exposureProtection]!;
      expect(filter.kind, DiveColumnFilterKind.enumValue);
      expect(filter.key, 'exposureProtection');
      expect(
        kUnfilterableDiveColumns,
        isNot(contains(DiveField.exposureProtection)),
      );
      final dives = appQueryRegistry.entityFor(QuerySubject.dives);
      expect(dives.field('exposureProtection')!.enumValues, [
        for (final v in ExposureProtection.values) v.name,
      ]);
    });

    test('a cell offers Only and Exclude for the suit it shows', () {
      final o = diveCellFilterOptions(
        field: DiveField.exposureProtection,
        dive: base.copyWith(exposureProtection: ExposureProtection.drysuit),
        units: const UnitFormatter(AppSettings()),
        prefs: kMetricPrefs,
        surfaceIntervals: const {},
      );
      expect(o.map((x) => x.kind), [
        CellFilterKind.only,
        CellFilterKind.exclude,
      ]);
      final rule = o.first.rule as ConditionNode;
      expect(rule.path, FieldPath(['exposureProtection']));
      expect(
        rule.value,
        isA<EnumValue>().having((v) => v.name, 'name', 'drysuit'),
      );
    });

    test('a cell filters on the suit in the gear', () {
      final o = diveCellFilterOptions(
        field: DiveField.exposureProtection,
        dive: suited,
        units: const UnitFormatter(AppSettings()),
        prefs: kMetricPrefs,
        surfaceIntervals: const {},
      );
      final rule = o.first.rule as ConditionNode;
      expect(
        rule.value,
        isA<EnumValue>().having((v) => v.name, 'name', 'drysuit'),
      );
    });

    test('an empty cell offers none and any', () {
      final o = diveCellFilterOptions(
        field: DiveField.exposureProtection,
        dive: base,
        units: const UnitFormatter(AppSettings()),
        prefs: kMetricPrefs,
        surfaceIntervals: const {},
      );
      expect(o.map((x) => x.kind), [
        CellFilterKind.noValue,
        CellFilterKind.anyValue,
      ]);
    });
  });

  group('the query', () {
    late AppDatabase db;
    const now = 1735689600000;

    setUp(() async {
      db = await setUpTestDatabase();
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('me', 'Me', $now, $now)",
      );
      await db.customStatement(
        'INSERT INTO dives (id, diver_id, dive_date_time, '
        'exposure_protection, created_at, updated_at) VALUES '
        "('dry', 'me', $now, 'drysuit', $now, $now), "
        "('wet', 'me', $now, 'wetsuit', $now, $now), "
        "('unset', 'me', $now, NULL, $now, $now), "
        "('gearDry', 'me', $now, 'shorty', $now, $now), "
        "('gearSemi', 'me', $now, NULL, $now, $now)",
      );
      // gearDry: a shorty picked, but a wetsuit and a drysuit in the gear.
      // gearSemi: nothing picked, a semi-dry wetsuit in the gear.
      await db.customStatement(
        'INSERT INTO equipment (id, name, type, created_at, updated_at) '
        "VALUES ('wet1', 'Full', 'wetsuit', $now, $now), "
        "('dry1', 'Dry', 'drysuit', $now, $now), "
        "('semi1', 'Semi', 'wetsuit', $now, $now), "
        "('hood1', 'Hood', 'hood', $now, $now)",
      );
      await db.customStatement(
        'INSERT INTO equipment_attributes (id, equipment_id, attr_key, '
        'is_custom, value_text, created_at, updated_at) VALUES '
        "('a1', 'semi1', 'suit_style', 0, ' semi_dry ', $now, $now)",
      );
      await db.customStatement(
        'INSERT INTO dive_equipment (dive_id, equipment_id) VALUES '
        "('gearDry', 'wet1'), ('gearDry', 'dry1'), "
        "('gearSemi', 'semi1'), ('wet', 'hood1')",
      );
    });
    tearDown(tearDownTestDatabase);

    final dives = appQueryRegistry.entityFor(QuerySubject.dives);
    final parser = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 9, 28),
        names: const MapNameResolver({}),
      ),
    );

    Future<Set<String>> ids(String text) async {
      final parsed = parser.parse(text);
      expect(parsed, isA<ParseOk>(), reason: '$parsed');
      final node = (parsed as ParseOk).node;
      expect(validateQuery(node, dives, appQueryRegistry), isEmpty);
      final q = compileQuery(node, dives, appQueryRegistry);
      final rows = await db
          .customSelect(
            q.idSubquery(),
            variables: [for (final p in q.params) Variable(p)],
          )
          .get();
      return rows.map((r) => r.read<String>('id')).toSet();
    }

    test('matches the suit worn', () async {
      expect(await ids('exposureProtection = drysuit'), {'dry', 'gearDry'});
      expect(await ids('exposureProtection != drysuit'), {'wet', 'gearSemi'});
    });

    // None is a suit value, so an unrecorded suit is NOT ...:any.
    test('tells no suit apart from an unrecorded one', () async {
      expect(await ids('NOT exposureProtection:any'), {'unset'});
      expect(await ids('exposureProtection = none'), isEmpty);
    });

    test('the warmest suit in the gear wins over the dive\'s pick', () async {
      expect(await ids('exposureProtection = shorty'), isEmpty);
      expect(await ids('exposureProtection = semiDry'), {'gearSemi'});
      expect(await ids('exposureProtection = wetsuit'), {'wet'});
    });
  });
}
