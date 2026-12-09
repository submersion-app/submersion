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

/// The most dives one call fetches for. Each place and day is one archive
/// request, paced as the app paces them, so a call stays well inside a
/// client's timeout; an agent sends the rest in further calls.
const kMaxConditionsFetchDives = 50;

/// Why a dive named in a fetch is left out of its plan.
enum ConditionsSkip {
  notFound('not_found'),
  otherDiver('other_diver'),
  planned('planned'),
  noLocation('no_location'),
  complete('complete');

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
  }) : _loader = loader,
       _planner = planner,
       _store = store,
       _conditions = conditions,
       _clock = clock ?? DateTime.now;

  final DiverContextLoader _loader;
  final WritePlanner _planner;
  final WritePlanStore _store;
  final BulkConditionsService _conditions;
  final DateTime Function() _clock;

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
      'most $kMaxConditionsFetchDives dives per call; send the rest in '
      'further calls. To find dives without weather, query dives whose '
      'weather_fetched_at or weather_code is empty. The result is a '
      'preview_changes plan with a fetch section: dives updated, dives the '
      'archive had no data for (unavailable), dives whose gaps the archive '
      'could not fill (nothing_to_fill), and dives skipped with a reason: '
      'not_found, other_diver (diver_id given and the dive is another '
      'profile\'s), planned, no_location, or complete (every column set; '
      'use refetch to replace it).';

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
      } else if (!refetch && !hasConditionsGap(rows[id]!)) {
        skipped[id] = ConditionsSkip.complete;
      } else {
        toFetch.add(candidate);
      }
    }

    final fetchedAt = _clock();
    final operations = <UpdateOp>[];
    final unavailable = <String>[];
    final nothingToFill = <String>[];
    await _conditions.fetchEach(
      toFetch,
      onEach: (candidate, weather) async {
        final fields = weather == null
            ? null
            : conditionsFetchFields(
                rows[candidate.id]!,
                weather,
                refetch: refetch,
                fetchedAt: fetchedAt,
              );
        if (fields == null) {
          unavailable.add(candidate.id);
        } else if (fields.isEmpty) {
          nothingToFill.add(candidate.id);
        } else {
          operations.add(
            UpdateOp(
              index: operations.length,
              entity: 'dives',
              id: candidate.id,
              fields: fields,
              relations: const {},
            ),
          );
        }
      },
    );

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
        'skipped': [
          for (final MapEntry(key: id, value: reason) in skipped.entries)
            {'id': id, 'reason': reason.wire},
        ],
      },
    };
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
    final ids = {for (final id in raw) id as String}.toList();
    if (ids.length > kMaxConditionsFetchDives) {
      throw AgentToolException(
        AgentToolErrorCode.invalidArgument,
        'One call fetches for at most $kMaxConditionsFetchDives dives; send '
        'the rest in another call.',
        details: {'dive_ids': ids.length},
      );
    }
    return ids;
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
