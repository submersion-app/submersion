import 'package:drift/drift.dart' hide isNull, isNotNull;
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
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';
import 'package:submersion/features/dive_log/query/dive_cell_filter_options.dart';
import 'package:submersion/features/dive_log/query/dive_column_filters.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../helpers/test_database.dart';

/// Weather conditions as a dive table column and filter (#5578): the first
/// query field whose row holds a set.
void main() {
  final l10n = AppLocalizationsEn();
  final base = Dive(id: 'd', dateTime: DateTime.utc(2026, 4, 1, 9));

  group('the column', () {
    test('is a weather field appended after every saved name', () {
      const field = DiveField.weatherConditions;
      expect(DiveField.values.last, field);
      expect(field.category, DiveField.precipitation.category);
      expect(field.localizedDisplayName(l10n), 'Weather Conditions');
      expect(field.localizedShortLabel(l10n), 'Conditions');
      expect(diveFieldFromName('weatherConditions'), field);
    });

    test('shows the conditions, or nothing when none were recorded', () {
      const field = DiveField.weatherConditions;
      final stormy = base.copyWith(
        weatherConditions: {WeatherCondition.storm, WeatherCondition.fog},
      );
      expect(field.extractFromDive(stormy), 'Fog, Storm');
      expect(field.extractFromDive(base), isNull);
    });
  });

  group('the column filter', () {
    test('filters on the weatherConditions set field', () {
      final filter = kDiveColumnFilters[DiveField.weatherConditions]!;
      expect(filter.kind, DiveColumnFilterKind.enumSet);
      expect(filter.key, 'weatherConditions');
      expect(
        kUnfilterableDiveColumns,
        isNot(contains(DiveField.weatherConditions)),
      );
      final dives = appQueryRegistry.entityFor(QuerySubject.dives);
      expect(dives.field('weatherConditions')!.enumValues, [
        for (final v in WeatherCondition.values) v.name,
      ]);
    });

    test('cell menu on B offers with and without fog and storm', () {
      final o = diveCellFilterOptions(
        field: DiveField.weatherConditions,
        dive: base.copyWith(
          weatherConditions: {WeatherCondition.storm, WeatherCondition.fog},
        ),
        units: const UnitFormatter(AppSettings()),
        prefs: kMetricPrefs,
        surfaceIntervals: const {},
      );
      expect(o.map((x) => (x.kind, x.valueLabel)), [
        (CellFilterKind.withValue, 'Fog'),
        (CellFilterKind.withoutValue, 'Fog'),
        (CellFilterKind.withValue, 'Storm'),
        (CellFilterKind.withoutValue, 'Storm'),
      ]);
      final rule = o.first.rule as ConditionNode;
      expect(rule.path, FieldPath(['weatherConditions']));
      expect(rule.op, QueryOp.eq);
      expect(rule.value, isA<EnumValue>().having((v) => v.name, 'name', 'fog'));
    });

    test('an empty cell offers none and any', () {
      final o = diveCellFilterOptions(
        field: DiveField.weatherConditions,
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
        'INSERT INTO dives (id, dive_date_time, weather_conditions, '
        'created_at, updated_at) VALUES '
        "('A', $now, '[\"fog\"]', $now, $now), "
        "('B', $now, '[\"fog\",\"storm\"]', $now, $now), "
        "('C', $now, '[\"storm\"]', $now, $now), "
        "('D', $now, NULL, $now, $now), "
        "('E', $now, 'not json', $now, $now), "
        // A newer peer's name and a non-string read as none in the app;
        // a name cased differently reads as that condition.
        "('F', $now, '[\"mist\",3]', $now, $now), "
        "('G', $now, '[\" Haze \"]', $now, $now)",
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

    test('eq fog finds A and B', () async {
      expect(await ids('weatherConditions = fog'), {'A', 'B'});
    });

    test('neq skips dives with no set', () async {
      expect(await ids('weatherConditions != fog'), {'C', 'G'});
    });

    test('in (haze, storm) finds B, C and G', () async {
      expect(await ids('weatherConditions in [haze, storm]'), {'B', 'C', 'G'});
    });

    test(':none finds D, and a malformed value reads as none', () async {
      expect(await ids('weatherConditions:none'), {'D', 'E', 'F'});
      expect(await ids('weatherConditions:any'), {'A', 'B', 'C', 'G'});
    });

    test('unknown names count as none, as the app reads them', () async {
      expect(await ids('weatherConditions != fog'), {'C', 'G'});
    });

    test('only a top-level array counts, trimmed as Dart trims', () async {
      // An object and a bare string read as none in the app; a name
      // padded with a no-break space or a tab reads as that condition.
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, weather_conditions, '
        'created_at, updated_at) VALUES '
        "('H', $now, '{\"x\":\"fog\"}', $now, $now), "
        "('I', $now, '\"fog\"', $now, $now), "
        "('J', $now, '[\" Haze \"]', $now, $now), "
        "('K', $now, '[\"\\tfog\\n\"]', $now, $now)",
      );

      expect(await ids('weatherConditions = fog'), {'A', 'B', 'K'});
      expect(await ids('weatherConditions = haze'), {'G', 'J'});

      final stored = {
        for (final row in await db.select(db.dives).get())
          row.id: row.weatherConditions,
      };
      expect(await ids('weatherConditions:any'), {
        for (final e in stored.entries)
          if (decodeWeatherConditions(e.value).isNotEmpty) e.key,
      });
    });
  });
}
