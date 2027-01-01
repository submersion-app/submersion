import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart' as enums;
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/syntax/query_printer.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/query/dive_cell_filter_options.dart';
import 'package:submersion/features/dive_log/query/dive_query_entity.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// A cell's filter menu holds the dive that was clicked (#2984).
void main() {
  const metric = UnitFormatter(AppSettings());
  final imperial = UnitFormatter(
    const AppSettings().copyWith(depthUnit: DepthUnit.feet),
  );
  const feetPrefs = UnitPrefs(
    depth: DepthUnit.feet,
    temperature: TemperatureUnit.celsius,
    pressure: PressureUnit.bar,
    weight: WeightUnit.kilograms,
    volume: VolumeUnit.liters,
  );
  final base = Dive(id: 'd', dateTime: DateTime.utc(2026, 4, 1, 9));

  List<CellFilterOption> options(
    DiveField f,
    Dive d, {
    UnitFormatter units = metric,
    UnitPrefs prefs = kMetricPrefs,
    Map<String, Duration?>? si = const {},
    Set<String>? computers,
    AppLocalizations? l10n,
  }) => diveCellFilterOptions(
    field: f,
    dive: d,
    units: units,
    prefs: prefs,
    surfaceIntervals: si,
    knownComputerIds: computers,
    l10n: l10n,
  );

  (double, double) betweenOf(QueryNode n) {
    final items = ((n as ConditionNode).value! as ListValue).items;
    return ((items[0] as NumberValue).value, (items[1] as NumberValue).value);
  }

  test('a site offers Only and Exclude by id', () {
    final d = base.copyWith(
      site: const DiveSite(id: 's1', name: 'Salt Pier'),
    );
    final o = options(DiveField.siteName, d);
    expect(o.map((x) => x.kind), [CellFilterKind.only, CellFilterKind.exclude]);
    expect(
      o.first.rule,
      ConditionNode(
        FieldPath(['site']),
        QueryOp.eq,
        const RefValue('s1', 'Salt Pier'),
      ),
    );
    expect(o.last.rule, NotNode(o.first.rule));
    expect(o.first.valueLabel, 'Salt Pier');
  });

  test('an empty cell offers none and any', () {
    final o = options(DiveField.siteName, base);
    expect(o.map((x) => x.kind), [
      CellFilterKind.noValue,
      CellFilterKind.anyValue,
    ]);
    expect((o.first.rule as ConditionNode).op, QueryOp.isEmpty);
  });

  test('a depth Only keeps the clicked dive inside the displayed step', () {
    final o = options(DiveField.maxDepth, base.copyWith(maxDepth: 23.4167));
    expect(o.map((x) => x.kind), [
      CellFilterKind.only,
      CellFilterKind.atLeast,
      CellFilterKind.atMost,
    ]);
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, closeTo(23.35, 1e-9));
    expect(hi, closeTo(23.45, 1e-9));
    expect(o.first.valueLabel, metric.formatDepth(23.4167));
  });

  test('an altitude cell reads the site when the dive has none (#5783)', () {
    final d = base.copyWith(
      site: const DiveSite(id: 's1', name: 'Lake', altitude: 900.4),
    );
    final o = options(DiveField.altitude, d);
    expect(o.map((x) => x.kind), [
      CellFilterKind.only,
      CellFilterKind.atLeast,
      CellFilterKind.atMost,
    ]);
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, closeTo(899.5, 1e-9));
    expect(hi, closeTo(900.5, 1e-9));
  });

  // Issue #5214: a cell shown as 0.5m filtered on 0.5 to 1.5 m, taking in
  // dives shown as 1.4m.
  test('a visibility under 2 filters on the tenth its cell shows', () {
    final o = options(
      DiveField.visibility,
      base.copyWith(visibilityMeters: 0.5),
    );
    expect(o.first.valueLabel, '0.5m');
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, closeTo(0.45, 1e-9));
    expect(hi, closeTo(0.55, 1e-9));
  });

  test('a visibility shown as 2 reaches down only to 1.95', () {
    // 1.97 m is shown as 2m; 1.9 m as 1.9m, which the rule must leave out.
    final o = options(
      DiveField.visibility,
      base.copyWith(visibilityMeters: 1.97),
    );
    expect(o.first.valueLabel, '2m');
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, closeTo(1.95, 1e-9));
    expect(hi, closeTo(2.5, 1e-9));
  });

  test('a visibility from 2 up keeps the whole step', () {
    final o = options(
      DiveField.visibility,
      base.copyWith(visibilityMeters: 12.4),
    );
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, closeTo(11.5, 1e-9));
    expect(hi, closeTo(12.5, 1e-9));
  });

  // Issue #5197: the swell column is filterable, so its cell offers the
  // tenth it shows; a band pick, like a visibility range, offers nothing.
  test('a swell height filters on the tenth its cell shows', () {
    final o = options(DiveField.swellHeight, base.copyWith(swellHeight: 0.8));
    expect(o.map((x) => x.kind), [
      CellFilterKind.only,
      CellFilterKind.atLeast,
      CellFilterKind.atMost,
    ]);
    expect(o.first.valueLabel, '0.8m');
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, closeTo(0.75, 1e-9));
    expect(hi, closeTo(0.85, 1e-9));
    final band = base.copyWith(swellMinMeters: 0.5, swellMaxMeters: 1.25);
    expect(options(DiveField.swellHeight, band), isEmpty);
  });

  test('imperial depth rounds in feet and still holds the clicked dive', () {
    final o = options(
      DiveField.maxDepth,
      base.copyWith(maxDepth: 23.4167),
      units: imperial,
      prefs: feetPrefs,
    );
    final (lo, hi) = betweenOf(o.first.rule);
    expect(lo, lessThanOrEqualTo(23.4167));
    expect(hi, greaterThanOrEqualTo(23.4167));
    // 76.8 ft plus or minus 0.05 ft, stored in metres.
    expect(hi - lo, closeTo(0.1 * 0.3048, 1e-9));
    final atLeast = (o[1].rule as ConditionNode).value! as NumberValue;
    expect(atLeast.value, lessThanOrEqualTo(23.4167));
    final atMost = (o[2].rule as ConditionNode).value! as NumberValue;
    expect(atMost.value, greaterThanOrEqualTo(23.4167));
  });

  test('durations use whole minutes', () {
    final o = options(
      DiveField.bottomTime,
      base.copyWith(bottomTime: const Duration(minutes: 47, seconds: 50)),
    );
    expect((o.first.rule as ConditionNode).value, const NumberValue(47, null));
  });

  // The `runtime` field reads the measured runtime, as the cell shows it
  // (issue #3304), so a runtime from entry and exit offers its rule too.
  test('a runtime measured from entry and exit offers its rule', () {
    final o = options(
      DiveField.runtime,
      base.copyWith(
        entryTime: DateTime.utc(2026, 4, 1, 9),
        exitTime: DateTime.utc(2026, 4, 1, 9, 50, 30),
      ),
    );
    expect((o.first.rule as ConditionNode).value, const NumberValue(50, null));
  });

  test('a bottom time alone leaves the runtime empty', () {
    final o = options(
      DiveField.runtime,
      base.copyWith(bottomTime: const Duration(minutes: 40)),
    );
    expect(o.map((x) => x.kind), [
      CellFilterKind.noValue,
      CellFilterKind.anyValue,
    ]);
  });

  test('surface interval reads the computed map', () {
    final o = options(
      DiveField.surfaceInterval,
      base,
      si: const {'d': Duration(minutes: 65)},
    );
    expect((o.first.rule as ConditionNode).value, const NumberValue(65, null));
  });

  test('a long interval filters on the whole span its cell shows', () {
    // 9430 and 9462 minutes both read "6d 13h": the filter picked from one
    // must keep the other (issue #3119).
    final o = options(
      DiveField.surfaceInterval,
      base,
      si: const {'d': Duration(minutes: 9462)},
    );
    expect(o.first.valueLabel, '6d 13h');
    expect(betweenOf(o.first.rule), (9420.0, 9479.0));
    final atLeast = (o[1].rule as ConditionNode).value! as NumberValue;
    expect(atLeast.value, 9420);
    final atMost = (o[2].rule as ConditionNode).value! as NumberValue;
    expect(atMost.value, 9479);
    for (final option in o) {
      expect(
        validateQuery(option.rule, diveQueryEntity, appQueryRegistry),
        isEmpty,
        reason: '${option.kind}',
      );
    }
  });

  test('a year-plus interval filters on the whole day its cell shows', () {
    // 400 days 5 hours reads "1y 35d".
    final o = options(
      DiveField.surfaceInterval,
      base,
      si: const {'d': Duration(days: 400, hours: 5)},
    );
    expect(o.first.valueLabel, '1y 35d');
    expect(betweenOf(o.first.rule), (576000.0, 577439.0));
    for (final option in o) {
      expect(
        validateQuery(option.rule, diveQueryEntity, appQueryRegistry),
        isEmpty,
        reason: '${option.kind}',
      );
    }
  });

  test('an unloaded interval map offers nothing for an unstored interval', () {
    // The cell shows "--" until the map arrives; "no value" would then drop
    // a dive whose interval the query computes.
    expect(options(DiveField.surfaceInterval, base, si: null), isEmpty);
  });

  test('an unloaded interval map still offers a stored interval', () {
    final o = options(
      DiveField.surfaceInterval,
      base.copyWith(surfaceInterval: const Duration(minutes: 40)),
      si: null,
    );
    expect((o.first.rule as ConditionNode).value, const NumberValue(40, null));
  });

  group('dive computer', () {
    final linked = base.copyWith(
      computerId: 'c1',
      diveComputerModel: 'Perdix 2',
    );

    test('a confirmed computer row offers Only and Exclude', () {
      final o = options(DiveField.diveComputerModel, linked, computers: {'c1'});
      expect(o.map((x) => x.kind), [
        CellFilterKind.only,
        CellFilterKind.exclude,
      ]);
      expect(
        (o.first.rule as ConditionNode).value,
        const RefValue('c1', 'Perdix 2'),
      );
    });

    test('a link with no computer row offers nothing', () {
      // `computer = c1` joins dive_computers: with no row it drops the dive.
      expect(
        options(DiveField.diveComputerModel, linked, computers: {'c2'}),
        isEmpty,
      );
    });

    test('unloaded computers offer nothing', () {
      expect(options(DiveField.diveComputerModel, linked), isEmpty);
    });

    test('a dive with no attributed computer offers nothing', () {
      // `computer:none` also counts dive-computer gear and recording
      // sources (#5703), which the cell cannot see: "no value" could drop
      // the very dive it was offered on.
      expect(
        options(DiveField.diveComputerModel, base, computers: {'c1'}),
        isEmpty,
      );
    });
  });

  test('a date offers Only, On or after, On or before by day', () {
    final o = options(
      DiveField.dateTime,
      base.copyWith(entryTime: DateTime.utc(2026, 4, 1, 9)),
    );
    expect(o.map((x) => x.kind), [
      CellFilterKind.only,
      CellFilterKind.onOrAfter,
      CellFilterKind.onOrBefore,
    ]);
    expect(
      (o.first.rule as ConditionNode).value,
      DateValue(DateTime.utc(2026, 4, 1)),
    );
  });

  test('tags offer With and Without per tag', () {
    final at = DateTime.utc(2026, 1, 1);
    final o = options(
      DiveField.tags,
      base.copyWith(
        tags: [
          Tag(id: 't1', name: 'Night', createdAt: at, updatedAt: at),
          Tag(id: 't2', name: 'Wreck', createdAt: at, updatedAt: at),
        ],
      ),
    );
    expect(o.map((x) => x.kind), [
      CellFilterKind.withValue,
      CellFilterKind.withoutValue,
      CellFilterKind.withValue,
      CellFilterKind.withoutValue,
    ]);
    expect(o[2].valueLabel, 'Wreck');
  });

  test('a buddy option names the buddy with its suffix, but the rule keeps '
      'the bare name (issue #5795)', () {
    final at = DateTime.utc(2026, 1, 1);
    final o = options(
      DiveField.buddy,
      base.copyWith(
        buddies: [
          BuddyWithRole(
            buddy: Buddy(
              id: 'eg',
              name: 'Test Buddy',
              nameSuffix: 'Egypt',
              createdAt: at,
              updatedAt: at,
            ),
            roles: [DiveRole.builtInBuddy()],
          ),
        ],
      ),
    );
    expect(o.first.valueLabel, 'Test Buddy (Egypt)');
    expect(
      (o.first.rule as ConditionNode).value,
      const RefValue('eg', 'Test Buddy'),
    );
  });

  test('a boat offers Only and Exclude by its text, an empty one none/any', () {
    final o = options(DiveField.boatName, base.copyWith(boatName: 'Sea Hawk'));
    expect(
      o.first.rule,
      ConditionNode(
        FieldPath(['boatName']),
        QueryOp.eq,
        const StringValue('Sea Hawk'),
      ),
    );
    expect(
      options(
        DiveField.boatName,
        base.copyWith(boatName: ''),
      ).map((x) => x.kind),
      [CellFilterKind.noValue, CellFilterKind.anyValue],
    );
  });

  test('an enum offers Only and Exclude by name', () {
    final o = options(
      DiveField.diveMode,
      base.copyWith(diveMode: enums.DiveMode.ccr),
    );
    expect(
      (o.first.rule as ConditionNode).value,
      isA<EnumValue>().having((v) => v.name, 'name', 'ccr'),
    );
  });

  // The `entryMethod` field reads the site's sole method too (issue #3806),
  // so the cell and the rule it offers agree on what the dive shows.
  test('an entry method inherited from the site offers its rule', () {
    final d = base.copyWith(
      site: const DiveSite(
        id: 's',
        name: 'S',
        entryMethods: [enums.EntryMethod.shore],
      ),
    );
    expect(
      (options(DiveField.entryMethod, d).first.rule as ConditionNode).value,
      isA<EnumValue>().having((v) => v.name, 'name', 'shore'),
    );
  });

  // The cell names the method in the app language, so its menu must too
  // (issue #6380).
  test('an entry or exit method is named as its cell names it', () {
    final d = base.copyWith(
      entryMethod: enums.EntryMethod.shore,
      exitMethod: enums.EntryMethod.shore,
    );
    for (final (l10n, name) in [
      (AppLocalizationsEn(), 'Shore'),
      (AppLocalizationsDe(), 'Ufer'),
    ]) {
      for (final field in [DiveField.entryMethod, DiveField.exitMethod]) {
        expect(options(field, d, l10n: l10n).map((o) => o.valueLabel), [
          name,
          name,
        ], reason: '$field ${l10n.localeName}');
      }
    }
  });

  // The rule is saved and synced, and its text can be edited, so it holds the
  // stored name alone: a translated label would print in every language and
  // the parser would refuse it.
  test('an enum rule holds no display text and reads back', () {
    final d = base.copyWith(
      entryMethod: enums.EntryMethod.shore,
      exitMethod: enums.EntryMethod.shore,
      diveMode: enums.DiveMode.ccr,
    );
    final printer = QueryPrinter(
      appQueryRegistry,
      diveQueryEntity,
      kMetricPrefs,
    );
    final parser = QueryParser(
      appQueryRegistry,
      diveQueryEntity,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 4, 1),
        names: const MapNameResolver({}),
      ),
    );
    for (final field in [
      DiveField.entryMethod,
      DiveField.exitMethod,
      DiveField.diveMode,
    ]) {
      for (final o in options(field, d, l10n: AppLocalizationsDe())) {
        expect('${queryNodeToJson(o.rule)}', isNot(contains('label')));
        final text = printer.print(o.rule);
        final parsed = parser.parse(text);
        expect(parsed, isA<ParseOk>(), reason: text);
        expect((parsed as ParseOk).node, o.rule, reason: text);
      }
    }
  });

  group('derived display offers no items', () {
    test('a dive whose only participant is a guide', () {
      // The cell lists non-guide buddies ("--"), but `buddies` counts every
      // link, so "no buddy" would drop this dive.
      final at = DateTime.utc(2026, 1, 1);
      final d = base.copyWith(
        buddies: [
          BuddyWithRole(
            buddy: Buddy(id: 'g', name: 'Gil', createdAt: at, updatedAt: at),
            roles: [
              DiveRole(
                id: DiveRole.diveGuideId,
                name: 'Dive Guide',
                createdAt: at,
                updatedAt: at,
              ),
            ],
          ),
        ],
      );
      expect(options(DiveField.buddy, d), isEmpty);
    });

    test('legacy free-text buddy', () {
      expect(options(DiveField.buddy, base.copyWith(buddy: 'Sam')), isEmpty);
    });

    test('legacy visibility bucket', () {
      expect(
        options(
          DiveField.visibility,
          base.copyWith(visibility: enums.Visibility.good),
        ),
        isEmpty,
      );
    });

    test('total weight, which list loads never hydrate', () {
      // getAllDives loads weights as const [], so a row-weighted cell is "--"
      // while the weight field reads dive_weights: "no Total Weight" would
      // drop the clicked dive.
      expect(options(DiveField.totalWeight, base), isEmpty);
    });

    test('an entry time on another day than the dive date', () {
      // The cell shows the entry time; the date field reads dive_date_time.
      final d = Dive(
        id: 'd',
        dateTime: DateTime.utc(2026, 4, 1, 23, 30),
        entryTime: DateTime.utc(2026, 4, 2, 0, 10),
      );
      expect(options(DiveField.dateTime, d), isEmpty);
    });

    test('a dive name stored with padding', () {
      // The cell trims it; the name field compares the stored text.
      expect(
        options(DiveField.diveName, base.copyWith(name: ' Night dive ')),
        isEmpty,
      );
    });

    test('a dive name shown from its site', () {
      expect(
        options(
          DiveField.diveName,
          base.copyWith(
            site: const DiveSite(id: 's', name: 'S'),
          ),
        ),
        isEmpty,
      );
    });
  });

  group('every rule passes the query validator (sanity ranges)', () {
    void expectValid(List<CellFilterOption> o) {
      for (final option in o) {
        expect(
          validateQuery(option.rule, diveQueryEntity, appQueryRegistry),
          isEmpty,
          reason: '${option.kind}',
        );
      }
    }

    test('a 0.0 m depth clamps the lower bound to the field minimum', () {
      final o = options(DiveField.maxDepth, base.copyWith(maxDepth: 0));
      expect(o, isNotEmpty);
      expectValid(o);
      expect(betweenOf(o.first.rule).$1, 0);
    });

    test('a water temperature at the field maximum stays valid', () {
      expectValid(options(DiveField.waterTemp, base.copyWith(waterTemp: 45)));
    });

    test('a measured value outside the field range offers no items', () {
      // Clamped bounds could not include a 450 m dive.
      expect(
        options(DiveField.maxDepth, base.copyWith(maxDepth: 450)),
        isEmpty,
      );
    });

    test('a six-tank dive offers valid exact rules', () {
      final d = base.copyWith(
        tanks: [for (var i = 0; i < 6; i++) DiveTank(id: 't$i')],
      );
      final o = options(DiveField.tankCount, d);
      expect(o, hasLength(3));
      expectValid(o);
    });

    test('a rating outside the field range offers no items', () {
      // rating's sanity is 0..5; a synced row can carry anything.
      expect(options(DiveField.ratingStars, base.copyWith(rating: 9)), isEmpty);
    });
  });

  test('header-only and unfilterable columns offer nothing', () {
    expect(options(DiveField.notes, base.copyWith(notes: 'x')), isEmpty);
    // Altitude became filterable in #5783; surface pressure stays not.
    expect(
      options(DiveField.surfacePressure, base.copyWith(surfacePressure: 0.9)),
      isEmpty,
    );
  });
}
