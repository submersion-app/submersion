import 'package:submersion/core/database/database.dart' show AppDatabase, Dive;
import 'package:submersion/features/agent_access/data/diver_context.dart';
import 'package:submersion/features/agent_access/data/writes/change_set.dart';
import 'package:submersion/features/agent_access/data/writes/conditions_fetch_fields.dart';
import 'package:submersion/features/agent_access/data/writes/write_plan.dart';
import 'package:submersion/features/agent_access/data/writes/write_plan_store.dart';
import 'package:submersion/features/agent_access/data/writes/write_planner.dart';
import 'package:submersion/features/agent_access/domain/agent_tool.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart'
    show ConditionsCandidate;
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/domain/entities/weather_data.dart';

/// The most dives one call fetches for. Each place and day is one archive
/// request, paced as the app paces them; an agent sends the rest in further
/// calls.
const kMaxConditionsFetchDives = 50;

/// How long one call spends starting archive requests. Dives not reached by
/// then are reported as not_fetched for the agent to send again. The budget
/// is checked before each request, so the last one may still run for
/// [kConditionsRequestTimeout]: the two together stay under the minute an
/// MCP client commonly waits for a tool, even for 50 dives on 50 days.
const kConditionsFetchBudget = Duration(seconds: 40);

/// How long one archive request is waited for. A stalled place and day is
/// given up and its dives reported as not_fetched, not as unavailable: the
/// archive may well have their weather on the next call.
const kConditionsRequestTimeout = Duration(seconds: 15);

/// Why a dive named in a fetch is left out of its plan.
enum ConditionsSkip {
  notFound('not_found'),
  otherDiver('other_diver'),
  planned('planned'),
  noLocation('no_location'),
  complete('complete'),

  /// Moved, re-timed or given other weather while the archive was asked:
  /// the fetch is for where and when it was, or would overwrite the newer
  /// weather, so it is dropped as the app's own fetch drops it (#5427).
  changed('changed');

  const ConditionsSkip(this.wire);

  final String wire;
}

/// Fetches weather and conditions from the historical weather archive for
/// chosen dives, as the app's "Fetch conditions" does (#4355, #5345), and
/// returns what writing them would change as a plan for `apply_changes`.
///
/// The fetch is the app's own: [BulkConditionsService] finds where each dive
/// was, asks the archive once per place and day, and samples the dive's
/// entry hour. Nothing is written here. The fetched values go through the
/// planner as dive updates, so the diver allows them as any agent change,
/// the change log records them, and `revert_operation` undoes them.
class FetchConditionsTool implements AgentTool {
  FetchConditionsTool({
    required DiverContextLoader loader,
    required WritePlanner planner,
    required WritePlanStore store,
    required BulkConditionsService conditions,
    DateTime Function()? clock,
    Duration fetchBudget = kConditionsFetchBudget,
    Duration requestTimeout = kConditionsRequestTimeout,
  }) : _loader = loader,
       _planner = planner,
       _store = store,
       _conditions = conditions,
       _clock = clock ?? DateTime.now,
       _fetchBudget = fetchBudget,
       _requestTimeout = requestTimeout;

  final DiverContextLoader _loader;
  final WritePlanner _planner;
  final WritePlanStore _store;
  final BulkConditionsService _conditions;
  final DateTime Function() _clock;
  final Duration _fetchBudget;
  final Duration _requestTimeout;

  @override
  String get name => 'fetch_conditions';

  @override
  String get description =>
      'Fetches weather for chosen logged dives from the historical weather '
      'archive (Open-Meteo), as the app\'s Fetch conditions does, and works '
      'out what writing it would change. Like preview_changes it changes '
      'nothing: call apply_changes with the plan_id it returns, within '
      '${kWritePlanLifetime.inMinutes} minutes; revert_operation undoes the '
      'apply. Each dive is fetched for its site\'s coordinates, else its own '
      'entry or exit GPS fix, at its entry hour. It writes wind_speed_m_s, '
      'wind_direction, cloud_cover, precipitation, humidity_percent, '
      'weather_code, air_temp_c, surface_pressure_bar, weather_source '
      '(openMeteo) and weather_fetched_at; weather_description is never '
      'touched. By default it only fills empty columns and leaves weather a '
      'dive already has, and stamps the source only on a dive with none. '
      'With refetch true it replaces the fetched weather (a value the archive '
      'lacks clears the stored one) but still only fills air_temp_c and '
      'surface_pressure_bar, which often come from the dive computer. At '
      'most $kMaxConditionsFetchDives dives per call, and no archive request '
      'starts after ${kConditionsFetchBudget.inSeconds} seconds; send the '
      'rest in further calls. To find dives a fill can still help, use sql_query for logged '
      'dives (is_planned = 0) with any of wind_speed, wind_direction, '
      'cloud_cover, precipitation, humidity, weather_code, air_temp or '
      'surface_pressure null. The result is a preview_changes plan with a '
      'fetch section: dives updated, dives the archive had no data for '
      '(unavailable), dives whose gaps the archive could not fill '
      '(nothing_to_fill), dives the time limit or a stalled archive request '
      'left unfetched (not_fetched; send them again), and dives skipped '
      'with a reason: not_found, other_diver (diver_id given and the dive '
      'is another profile\'s; the entry carries that profile\'s diver_id), '
      'planned, no_location, complete (every column set; use refetch to '
      'replace it), or changed (moved, re-timed or its weather edited while '
      'the archive was asked; fetch it again).';

  @override
  Map<String, Object?> get inputSchema => {
    'type': 'object',
    'properties': {
      'label': {
        'type': 'string',
        'description':
            'What this change does, in the diver\'s language. The diver sees '
            'it when confirming and in the change log.',
      },
      'dive_ids': {
        'type': 'array',
        'minItems': 1,
        'maxItems': kMaxConditionsFetchDives,
        'items': {'type': 'string'},
        'description': 'The dives to fetch weather for.',
      },
      'refetch': {
        'type': 'boolean',
        'description':
            'Replace weather the dives already have. Default false: fill '
            'only empty columns.',
      },
      'diver_id': {
        'type': 'string',
        'description':
            'Only fetch for this profile\'s dives; others are skipped as '
            'other_diver. Leave out to fetch for any profile\'s dives.',
      },
    },
    'required': ['label', 'dive_ids'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> call(
    Map<String, Object?> args,
    AgentToolContext context,
  ) async {
    final label = _label(args['label']);
    final ids = _diveIds(args['dive_ids']);
    final refetch = _refetch(args['refetch']);
    final requestedDiver = args['diver_id'];
    if (requestedDiver != null && requestedDiver is! String) {
      throw const AgentToolException(
        AgentToolErrorCode.invalidArgument,
        'diver_id must be a string.',
      );
    }
    final diverId = requestedDiver == null
        ? null
        : await _loader.resolveDiverId(requestedDiver as String);

    final rows = await _rows(context.db, ids);
    final skipped = <String, ConditionsSkip>{};
    final eligible = <String>{};
    for (final id in ids) {
      final row = rows[id];
      if (row == null) {
        skipped[id] = ConditionsSkip.notFound;
      } else if (diverId != null && row.diverId != diverId) {
        skipped[id] = ConditionsSkip.otherDiver;
      } else if (row.isPlanned) {
        skipped[id] = ConditionsSkip.planned;
      } else {
        eligible.add(id);
      }
    }

    final located = eligible.isEmpty
        ? const <ConditionsCandidate>[]
        : await _conditions.candidates(diveIds: eligible, missingOnly: false);
    final byId = {for (final c in located) c.id: c};
    final toFetch = <ConditionsCandidate>[];
    for (final id in eligible) {
      final candidate = byId[id];
      if (candidate == null) {
        skipped[id] = ConditionsSkip.noLocation;
      } else if (!refetch && !hasConditionsGap(context.db, rows[id]!)) {
        skipped[id] = ConditionsSkip.complete;
      } else {
        toFetch.add(candidate);
      }
    }

    final fetchedAt = _clock();
    final deadline = fetchedAt.add(_fetchBudget);
    final fetched = <String, WeatherData?>{};
    await _conditions.fetchEach(
      toFetch,
      isCancelled: () => !_clock().isBefore(deadline),
      requestTimeout: _requestTimeout,
      onEach: (candidate, weather) async => fetched[candidate.id] = weather,
    );

    // The archive took a while, so what to write is decided on the dives as
    // they are now, as the app decides inside its write (#5427): a column
    // the diver or a sync filled meanwhile is kept, and a dive that moved or
    // was re-timed is not given weather for where and when it was.
    final now = fetched.isEmpty
        ? const <String, Dive>{}
        : await _rows(context.db, fetched.keys.toList());
    final nowLocated = fetched.isEmpty
        ? const <ConditionsCandidate>[]
        : await _conditions.candidates(
            diveIds: fetched.keys.toSet(),
            missingOnly: false,
          );
    final nowById = {for (final c in nowLocated) c.id: c};

    final operations = <UpdateOp>[];
    final unavailable = <String>[];
    final nothingToFill = <String>[];
    final notFetched = <String>[];
    for (final candidate in toFetch) {
      final id = candidate.id;
      if (!fetched.containsKey(id)) {
        notFetched.add(id);
        continue;
      }
      final row = now[id];
      if (row == null) {
        skipped[id] = ConditionsSkip.notFound;
        continue;
      }
      if (_changed(rows[id]!, row, candidate, nowById[id], refetch: refetch)) {
        skipped[id] = ConditionsSkip.changed;
        continue;
      }
      final weather = fetched[id];
      final fields = weather == null
          ? null
          : conditionsFetchFields(
              row,
              weather,
              refetch: refetch,
              fetchedAt: fetchedAt,
            );
      if (fields == null) {
        unavailable.add(id);
      } else if (fields.isEmpty) {
        nothingToFill.add(id);
      } else {
        operations.add(
          UpdateOp(
            index: operations.length,
            entity: 'dives',
            id: id,
            fields: fields,
            relations: const {},
          ),
        );
      }
    }

    final plan = await _planner.preview(
      context.db,
      ChangeSet(label: label, operations: operations),
      resolveDiver: _loader.resolveDiverId,
      clientName: context.clientName,
    );
    if (plan.applicable) _store.put(plan);
    return {
      ...plan.toJson(),
      'fetch': {
        'refetch': refetch,
        'updated': [for (final op in operations) op.id],
        'unavailable': unavailable,
        'nothing_to_fill': nothingToFill,
        'not_fetched': notFetched,
        'skipped': [
          for (final MapEntry(key: id, value: reason) in skipped.entries)
            {
              'id': id,
              'reason': reason.wire,
              // The profile the dive belongs to, for a follow-up call.
              if (reason == ConditionsSkip.otherDiver)
                'diver_id': rows[id]!.diverId,
            },
        ],
      },
    };
  }

  /// Whether the dive stored as [before] when the fetch began, now [after],
  /// is no longer the dive [fetchedFor] was fetched for: another diver, site,
  /// entry time or location ([located], null when it has none any more or is
  /// now planned). With [refetch], also when the weather a replace would
  /// overwrite changed, since that edit is the diver's newer word.
  static bool _changed(
    Dive before,
    Dive after,
    ConditionsCandidate fetchedFor,
    ConditionsCandidate? located, {
    required bool refetch,
  }) {
    if (located == null ||
        located.dateTime != fetchedFor.dateTime ||
        located.latitude != fetchedFor.latitude ||
        located.longitude != fetchedFor.longitude ||
        after.diverId != before.diverId ||
        after.siteId != before.siteId) {
      return true;
    }
    return refetch &&
        (after.windSpeed != before.windSpeed ||
            after.windDirection != before.windDirection ||
            after.cloudCover != before.cloudCover ||
            after.precipitation != before.precipitation ||
            after.humidity != before.humidity ||
            after.weatherCode != before.weatherCode ||
            after.weatherConditions != before.weatherConditions);
  }

  Future<Map<String, Dive>> _rows(AppDatabase db, List<String> ids) async {
    final rows = await (db.select(
      db.dives,
    )..where((d) => d.id.isIn(ids))).get();
    return {for (final row in rows) row.id: row};
  }

  static String _label(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) {
      throw const AgentToolException(
        AgentToolErrorCode.invalidArgument,
        'label is required: a short description in the diver\'s language.',
      );
    }
    if (raw.trim().length > kMaxChangeSetLabelLength) {
      throw const AgentToolException(
        AgentToolErrorCode.invalidArgument,
        'label holds at most $kMaxChangeSetLabelLength characters.',
      );
    }
    return raw.trim();
  }

  /// The ids in the order given, each once.
  static List<String> _diveIds(Object? raw) {
    if (raw is! List ||
        raw.isEmpty ||
        raw.any((id) => id is! String || id.isEmpty)) {
      throw const AgentToolException(
        AgentToolErrorCode.invalidArgument,
        'dive_ids must be a non-empty list of dive ids.',
      );
    }
    // Counted as sent, as the schema's maxItems counts it, so a client that
    // validates the schema and one that does not are refused alike.
    if (raw.length > kMaxConditionsFetchDives) {
      throw AgentToolException(
        AgentToolErrorCode.invalidArgument,
        'One call fetches for at most $kMaxConditionsFetchDives dives; send '
        'the rest in another call.',
        details: {'dive_ids': raw.length},
      );
    }
    return {for (final id in raw) id as String}.toList();
  }

  static bool _refetch(Object? raw) {
    if (raw == null) return false;
    if (raw is bool) return raw;
    throw const AgentToolException(
      AgentToolErrorCode.invalidArgument,
      'refetch must be true or false.',
    );
  }
}
