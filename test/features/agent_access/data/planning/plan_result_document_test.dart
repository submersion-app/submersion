import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/agent_access/data/planning/plan_request.dart';
import 'package:submersion/features/agent_access/data/planning/plan_request_series.dart';
import 'package:submersion/features/agent_access/data/planning/plan_result_document.dart';
import 'package:submersion/features/planner/data/services/stored_series_results.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// What `compute_plan` returns for each dive (issue #4203).
void main() {
  const config = PlanEngineConfig(gfLow: 30, gfHigh: 70);
  const ean21 = {'volume_l': 24, 'start_pressure_bar': 200};
  const ean50 = {
    'volume_l': 7,
    'start_pressure_bar': 200,
    'o2_fraction': 0.5,
    'role': 'deco',
  };

  List<Map<String, Object?>> compute(
    Map<String, Object?> args, {
    PlanEngineConfig? settings,
  }) {
    final built = storedSeriesFor(
      parsePlanRequest(args, settings: settings ?? config),
      follow: null,
      now: DateTime.utc(2026, 11, 14),
    );
    final computed = computeSeriesFromStored(
      built.stored,
      follow: null,
      config: settings ?? config,
    );
    return [
      for (final (i, result) in computed.results.indexed)
        planResultDocument(
          result,
          plan: built.stored.dives[i].plan,
          config: settings ?? config,
          inputs: built.inputs[i],
        ),
    ];
  }

  final deco = {
    'dives': [
      {
        'gf_high': 85,
        'tanks': [ean21, ean50],
        'bottom': {'depth_m': 45, 'time_s': 1500},
      },
    ],
  };

  test('a dive reports its ESOT, the day cap and the run (#5254)', () {
    final doc = compute(deco).single;
    expect(doc['esot_total'], isA<double>());
    expect(doc['esot_total'], greaterThan(0));
    expect(doc['esot_start'], 0.0);
    // An undated first dive is day one of a run.
    expect(doc['esot_day_cap'], 660.0);
    expect(doc['esot_run'], {'days': 1, 'allowed': 7});
  });

  test('a deco dive returns its schedule, stops and gas', () {
    final doc = compute(deco).single;
    final schedule = (doc['schedule']! as List).cast<Map>();
    expect(schedule, isNotEmpty);
    expect(schedule.first['kind'], 'descent');
    // The whole-minute column adds up to the runtime beside it, as on the
    // slate.
    final minutes = schedule.fold<int>(
      0,
      (sum, row) => sum + (row['duration_min']! as int),
    );
    expect(minutes, schedule.last['runtime_min']);
    expect(doc['runtime_s'], greaterThan(1500));
    expect(doc['max_depth_m'], 45);
    expect(doc['tts_at_bottom_s'], greaterThan(0));
    final stops = (doc['stops']! as List).cast<Map>();
    expect(stops, isNotEmpty);
    expect(stops.any((s) => s['o2_fraction'] == 0.5), isTrue);
    expect(stops.every((s) => s['tank'] is int), isTrue);
    final usage = (doc['tank_usage']! as List).cast<Map>();
    expect(usage.map((u) => u['tank']), [0, 1]);
    expect(usage.first['litres_used'], greaterThan(0));
    // The problem-solving allowance is its own figure, on the bottom gas
    // only, and minimum gas is read where the bottom ends (#4475).
    expect(usage.first['problem_solving_litres'], greaterThan(0));
    expect(usage.last['problem_solving_litres'], 0);
    expect(usage.first['bottom_end_pressure_bar'], isA<double>());
    expect(
      usage.first['min_gas_ascent_bar'],
      lessThan(usage.first['min_gas_bar']! as double),
    );
    expect(doc['cns_end_percent'], greaterThan(0));
    expect(doc['otu_total'], greaterThan(0));
    expect(doc['issues'], isA<List>());
  });

  test('a schedule row says where the loop changes setpoint (#5923)', () {
    final oc = (compute(deco).single['schedule']! as List).cast<Map>();
    expect(oc.every((row) => row['setpoint_change'] == false), isTrue);

    final ccr =
        (compute({
                  'dives': [
                    {
                      'mode': 'ccr',
                      'tanks': [
                        {
                          'volume_l': 3,
                          'o2_fraction': 1.0,
                          'role': 'oxygenSupply',
                        },
                        {'volume_l': 3, 'role': 'diluent'},
                      ],
                      'bottom': {'depth_m': 30, 'time_s': 1200},
                    },
                  ],
                }).single['schedule']!
                as List)
            .cast<Map>();
    expect(ccr.where((row) => row['setpoint_change'] == true), isNotEmpty);
  });

  test('a schedule row gives the highest ppO2 on it (#5923)', () {
    final rows =
        (compute(
                  {
                    'dives': [
                      {
                        'mode': 'ccr',
                        'tanks': [
                          {
                            'volume_l': 3,
                            'o2_fraction': 1.0,
                            'role': 'oxygenSupply',
                          },
                          {'volume_l': 3, 'role': 'diluent'},
                        ],
                        'bottom': {'depth_m': 40, 'time_s': 1800},
                      },
                    ],
                  },
                  settings: config.copyWith(
                    ccrAscentSetpointStages: const [
                      SetpointStage(depthMeters: 7.5, setpointBar: 1.6),
                    ],
                  ),
                ).single['schedule']!
                as List)
            .cast<Map>();
    final stop = rows.firstWhere(
      (row) => row['kind'] == 'stop' && row['depth_m'] == 6,
    );
    expect(stop['ppo2_bar'], lessThan(1.58));
    expect(stop['ppo2_peak_bar'], 1.6);
  });

  test('a deco dive has no NDL at the bottom, and says it is in deco', () {
    final doc = compute(deco).single;
    expect(doc['ndl_at_bottom_s'], isNull);
    expect(doc['in_deco_at_bottom'], isTrue);
  });

  test('a no-stop dive gives its NDL at the bottom', () {
    final doc = compute({
      'dives': [
        {
          'tanks': [ean21],
          'bottom': {'depth_m': 12, 'time_s': 600},
        },
      ],
    }).single;
    expect(doc['ndl_at_bottom_s'], greaterThan(0));
    expect(doc['in_deco_at_bottom'], isFalse);
  });

  test('a stop row gives the travel its whole minutes fold in', () {
    final doc = compute(deco).single;
    final schedule = (doc['schedule']! as List).cast<Map>();
    final stops = schedule.where((r) => r['kind'] == 'stop').toList();
    // The first stop's travel has a row of its own; each later stop folds
    // in the leg from the stop before.
    expect(stops.first['folded_travel'], isEmpty);
    final later = stops[1];
    final travel = (later['folded_travel']! as List).cast<Map>();
    expect(travel, isNotEmpty);
    expect(travel.first['from_depth_m'], stops.first['depth_m']);
    expect(travel.last['to_depth_m'], later['depth_m']);
    expect(travel.every((t) => (t['duration_s']! as int) > 0), isTrue);
    expect(travel.every((t) => t['tank'] is int), isTrue);
    // The row's whole minutes cover the travel and the stop together.
    final previousRuntime = stops.first['runtime_s']! as int;
    expect(
      later['runtime_s'],
      previousRuntime +
          travel.fold<int>(0, (s, t) => s + (t['duration_s']! as int)) +
          (later['duration_s']! as int),
    );
    // Rows that are not stops fold in nothing.
    expect(
      schedule.where((r) => r['kind'] != 'stop'),
      everyElement(isNot(contains('folded_travel'))),
    );
  });

  test('settings say whether the plan or the diver\'s Settings set them', () {
    final doc = compute(deco).single;
    final settings = doc['effective_settings']! as Map;
    expect(settings['gf_low'], {'value': 30, 'source': 'settings'});
    expect(settings['gf_high'], {'value': 85, 'source': 'plan'});
    expect(settings['water_type'], {'value': 'salt', 'source': 'default'});
    expect(settings['ascent_rate_m_min'], {
      'value': config.ascentRate,
      'source': 'settings',
    });
    // The problem-solving allowance tank_usage reports on its own.
    expect(settings['problem_solving_minutes'], {
      'value': config.problemSolvingMinutes,
      'source': 'settings',
    });
    expect(settings['sac_factor'], {
      'value': config.buddyFactor,
      'source': 'settings',
    });
    // Off in this config: ppo2_deco_bar governs every deco gas.
    expect(settings['ppo2_deco_bands_bar'], {
      'value': null,
      'source': 'settings',
    });
    expect(settings['max_o2_depth_m'], {'value': null, 'source': 'settings'});
    expect(settings['salinity_ppt'], {'value': null, 'source': 'default'});
    // What turn pressure, minimum gas and the OTU issue are worked from.
    expect(settings.keys, containsAll(['turn_pressure_rule', 'otu_limit']));
    expect(settings['sac_stressed_l_min'], {
      'value': config.sacBottom * config.sacStressedFactor,
      'source': 'settings',
    });
    expect(settings['otu_limit'], {
      'value': config.otuLimit,
      'source': 'default',
    });
    // Open circuit: no loop settings.
    expect(settings.containsKey('setpoint_low_bar'), isFalse);
    expect(settings.containsKey('bailout_gf_low'), isFalse);
  });

  test('a loop reports the setpoints it breathes', () {
    final built = storedSeriesFor(
      parsePlanRequest({
        'dives': [
          {
            'mode': 'ccr',
            'tanks': [
              {'volume_l': 3, 'o2_fraction': 1.0, 'role': 'oxygenSupply'},
              {'volume_l': 3, 'role': 'diluent'},
            ],
            'bottom': {'depth_m': 30, 'time_s': 1200},
          },
        ],
      }, settings: config),
      follow: null,
      now: DateTime.utc(2026, 11, 14),
    );
    final settings = effectiveSettings(built.stored.dives.single.plan, config);
    expect(settings['setpoint_low_bar'], {
      'value': config.ccrSetpointLow,
      'source': 'settings',
    });
    expect(settings['setpoint_high_bar'], {
      'value': config.ccrSetpointHigh,
      'source': 'settings',
    });
    expect(settings['setpoint_switch_depth_m'], {
      'value': config.ccrSetpointSwitchDepth,
      'source': 'settings',
    });

    // The bailout's GF: the diver's own, theirs for a bailout, or the plan's
    // (issue #5924).
    final loop = built.stored.dives.single.plan;
    List<Object?> bailoutGf(DivePlan plan, PlanEngineConfig config) {
      final own = effectiveSettings(plan, config);
      return [own['bailout_gf_low'], own['bailout_gf_high']];
    }

    expect(bailoutGf(loop, config), [
      {'value': 30, 'source': 'settings'},
      {'value': 70, 'source': 'settings'},
    ]);
    expect(bailoutGf(loop.copyWith(gfLow: 40, gfHigh: 80), config), [
      {'value': 40, 'source': 'plan'},
      {'value': 80, 'source': 'plan'},
    ]);
    expect(
      bailoutGf(
        loop.copyWith(gfLow: 40, bailoutGfHigh: 95),
        config.copyWith(bailoutGfLow: 90, bailoutGfHigh: 100),
      ),
      [
        {'value': 90, 'source': 'settings'},
        {'value': 95, 'source': 'plan'},
      ],
    );
    // A low held to the high is the high's value, whoever set the low.
    expect(
      bailoutGf(
        loop.copyWith(bailoutGfHigh: 80),
        config.copyWith(bailoutGfLow: 100, bailoutGfHigh: 100),
      ),
      [
        {'value': 80, 'source': 'plan'},
        {'value': 80, 'source': 'plan'},
      ],
    );
    // One raised to the normal GF low is that value, with its source.
    expect(bailoutGf(loop.copyWith(gfLow: 60, bailoutGfLow: 20), config), [
      {'value': 60, 'source': 'plan'},
      {'value': 70, 'source': 'settings'},
    ]);
    expect(
      bailoutGf(loop.copyWith(bailoutGfLow: 10, bailoutGfHigh: 20), config),
      [
        {'value': 30, 'source': 'settings'},
        {'value': 30, 'source': 'settings'},
      ],
    );

    final own = built.stored.dives.single.plan.copyWith(
      setpointSwitchDepth: 6.0,
    );
    expect(effectiveSettings(own, config)['setpoint_switch_depth_m'], {
      'value': 6.0,
      'source': 'plan',
    });
    final off = built.stored.dives.single.plan.copyWith(
      setpointSwitchOff: true,
    );
    expect(effectiveSettings(off, config)['setpoint_switch_depth_m'], {
      'value': null,
      'source': 'plan',
    });
    // Off breathes the low setpoint at depth too.
    expect(effectiveSettings(off, config)['setpoint_high_bar'], {
      'value': config.ccrSetpointLow,
      'source': 'plan',
    });

    // No ascent stages in the diver's Settings; a plan's own are its own,
    // deepest first (#5923).
    expect(settings['ascent_setpoint_stages'], {
      'value': const <Object>[],
      'source': 'settings',
    });
    final staged = built.stored.dives.single.plan.copyWith(
      ascentSetpointStages: const [
        SetpointStage(depthMeters: 6, setpointBar: 1.5),
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
      ],
    );
    expect(effectiveSettings(staged, config)['ascent_setpoint_stages'], {
      'value': [
        {'depth_m': 21.0, 'setpoint_bar': 1.4},
        {'depth_m': 6.0, 'setpoint_bar': 1.5},
      ],
      'source': 'plan',
    });

    // A setpoint the plan sets is reported as the plan's.
    final custom = built.stored.dives.single.plan.copyWith(setpointLow: 0.9);
    expect(effectiveSettings(custom, config)['setpoint_low_bar'], {
      'value': 0.9,
      'source': 'plan',
    });
    expect(effectiveSettings(custom, config)['setpoint_high_bar'], {
      'value': config.ccrSetpointHigh,
      'source': 'settings',
    });
  });

  test('an SCR plan reports its loop flow and where it came from (#4660)', () {
    final built = storedSeriesFor(
      parsePlanRequest({
        'dives': [
          {
            'mode': 'scr',
            'scr_injection_rate_l_min': 7.5,
            'tanks': [
              {'volume_l': 7, 'o2_fraction': 0.5, 'role': 'diluent'},
            ],
            'bottom': {'depth_m': 18, 'time_s': 1800},
          },
        ],
      }, settings: config),
      follow: null,
      now: DateTime.utc(2026, 11, 14),
    );
    final settings = effectiveSettings(built.stored.dives.single.plan, config);
    expect(settings['scr_injection_rate_l_min'], {
      'value': 7.5,
      'source': 'plan',
    });
    expect(settings['scr_vo2_l_min'], {
      'value': config.scrVo2Lpm,
      'source': 'settings',
    });
    expect(settings.containsKey('pscr_vo2_l_min'), isFalse);
  });

  test('a pSCR plan reports its VO2 and no injection rate (#4660)', () {
    final built = storedSeriesFor(
      parsePlanRequest({
        'dives': [
          {
            'mode': 'pscr',
            'pscr_vo2_l_min': 0.9,
            'tanks': [
              {'volume_l': 7, 'o2_fraction': 0.32, 'role': 'diluent'},
            ],
            'bottom': {'depth_m': 18, 'time_s': 1800},
          },
        ],
      }, settings: config),
      follow: null,
      now: DateTime.utc(2026, 11, 14),
    );
    final settings = effectiveSettings(built.stored.dives.single.plan, config);
    expect(settings['pscr_vo2_l_min'], {'value': 0.9, 'source': 'plan'});
    expect(settings.containsKey('scr_injection_rate_l_min'), isFalse);
  });

  test('settings name the salinity, deco layers and air breaks used', () {
    const layered = PlanEngineConfig(
      ppO2DecoBandsEnabled: true,
      ppO2DecoBand1: 1.5,
      ppO2DecoBand2: 1.55,
      ppO2DecoBand3: 1.6,
      maxO2DepthEnabled: true,
      maxO2DepthMeters: 6,
      airBreakPolicy: AirBreakPolicy(),
    );
    final built = storedSeriesFor(
      parsePlanRequest({
        'dives': [
          {
            'salinity_ppt': 10,
            'tanks': [ean21, ean50],
            'bottom': {'depth_m': 45, 'time_s': 1500},
          },
        ],
      }, settings: layered),
      follow: null,
      now: DateTime.utc(2026, 11, 14),
    );
    final settings = effectiveSettings(built.stored.dives.single.plan, layered);
    // A salinity of the plan's own overrides the water type.
    expect(settings['salinity_ppt'], {'value': 10.0, 'source': 'plan'});
    expect(settings['ppo2_deco_bands_bar'], {
      'value': [1.5, 1.55, 1.6],
      'source': 'settings',
    });
    expect(settings['max_o2_depth_m'], {'value': 6.0, 'source': 'settings'});
    expect(settings['air_breaks'], {
      'value': {'o2_s': 12 * 60, 'break_s': 6 * 60},
      'source': 'settings',
    });
  });

  test('a carried tank starts at its pressure to the tenth of a bar', () {
    final docs = compute({
      'dives': [
        {
          'tanks': [ean21],
          'bottom': {'depth_m': 30, 'time_s': 1500},
        },
        {
          'surface_interval_s': 3600,
          'bottom': {'depth_m': 18, 'time_s': 2400},
        },
      ],
    });
    final carried =
        ((docs[1]['tank_usage']! as List).single as Map)['start_pressure_bar']!
            as double;
    expect(carried, lessThan(200));
    expect(carried, double.parse(carried.toStringAsFixed(1)));
  });

  test('a water type of the plan\'s own governs while it sets no '
      'salinity', () {
    final settings =
        compute({
              'dives': [
                {
                  ...(deco['dives']! as List).single as Map,
                  'water_type': 'fresh',
                },
              ],
            }).single['effective_settings']!
            as Map;
    expect(settings['water_type'], {'value': 'fresh', 'source': 'plan'});
    expect(settings['salinity_ppt'], {'value': null, 'source': 'default'});
  });

  test('inputs are what it was computed from, in the shape a save takes', () {
    final doc = compute(deco).single;
    final inputs = doc['resolved_inputs']! as Map;
    expect(inputs['gf_high'], 85);
    expect(inputs.containsKey('gf_low'), isFalse);
    expect(inputs['segments'], hasLength(2));
  });

  test('a dive raises its issues with type, severity and where', () {
    final doc = compute({
      'dives': [
        {
          'tanks': [
            {'volume_l': 11.1, 'start_pressure_bar': 200, 'o2_fraction': 0.36},
          ],
          'bottom': {'depth_m': 32, 'time_s': 1200},
        },
      ],
    }).single;
    final issues = (doc['issues']! as List).cast<Map>();
    final ppO2 = issues.firstWhere((i) => i['type'] == 'ppO2High');
    expect(ppO2['severity'], isA<String>());
    expect(ppO2['message'], isA<String>());
    expect(ppO2['at_depth_m'], isA<num>());
  });

  test('a later dive says what it carried in', () {
    final docs = compute({
      'dives': [
        {
          'start_date_time': '2026-11-14T09:00:00Z',
          'tanks': [ean21, ean50],
          'bottom': {'depth_m': 30, 'time_s': 1500},
        },
        {
          'surface_interval_s': 5400,
          'bottom': {'depth_m': 18, 'time_s': 2400},
        },
      ],
    });
    expect(docs[0]['carried_in'], isNull);
    final carried = docs[1]['carried_in']! as Map;
    expect(carried['surface_interval_s'], 5400);
    expect(carried['cns_percent'], greaterThan(0));
    expect(carried['otu'], greaterThan(0));
    expect(carried['tissues_loaded'], isTrue);
    expect(carried['start_date_time'], startsWith('2026-11-14T'));
  });

  test('a later dive says how loaded its tissues start', () {
    Map<String, Object?> loadingAfter(int intervalS) {
      final docs = compute({
        'dives': [
          {
            'tanks': [ean21, ean50],
            'bottom': {'depth_m': 40, 'time_s': 1500},
          },
          {
            'surface_interval_s': intervalS,
            'bottom': {'depth_m': 18, 'time_s': 2400},
          },
        ],
      });
      return ((docs[1]['carried_in']! as Map)['tissue_loading']! as Map)
          .cast<String, Object?>();
    }

    final soon = loadingAfter(1800);
    final compartments = (soon['compartments']! as List).cast<Map>();
    expect(compartments, hasLength(16));
    expect(compartments.first['compartment'], 1);
    final leading = compartments.firstWhere(
      (c) => c['compartment'] == soon['leading_compartment'],
    );
    expect(leading['loading_percent'], soon['leading_loading_percent']);
    expect(
      compartments.map((c) => c['loading_percent'] as double),
      everyElement(lessThanOrEqualTo(soon['leading_loading_percent']! as num)),
    );

    // Taken as the dive starts, after the interval off-gasses it: a longer
    // interval carries in less.
    final later = loadingAfter(4 * 3600);
    expect(
      later['leading_loading_percent']! as double,
      lessThan(soon['leading_loading_percent']! as double),
    );
    expect(
      later['surface_gf_percent']! as double,
      lessThan(soon['surface_gf_percent']! as double),
    );
  });

  test('a first dive following nothing carries in no loading', () {
    expect(compute(deco).single['carried_in'], isNull);
  });
}
