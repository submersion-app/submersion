import 'package:submersion/features/agent_access/data/diver_context.dart';
import 'package:submersion/features/agent_access/data/records/record_catalog.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/resources/agent_resource.dart';
import 'package:submersion/features/agent_access/data/resources/query_language_resource.dart';
import 'package:submersion/features/agent_access/data/resources/schema_resource.dart';
import 'package:submersion/features/agent_access/data/resources/units_resource.dart';
import 'package:submersion/features/agent_access/data/sql/sql_window_runner.dart';
import 'package:submersion/features/agent_access/data/tools/apply_changes_tool.dart';
import 'package:submersion/features/agent_access/data/tools/compute_plan_tool.dart';
import 'package:submersion/features/agent_access/data/tools/fetch_conditions_tool.dart';
import 'package:submersion/features/agent_access/data/tools/get_records_tool.dart';
import 'package:submersion/features/agent_access/data/tools/list_divers_tool.dart';
import 'package:submersion/features/agent_access/data/tools/list_records_tool.dart';
import 'package:submersion/features/agent_access/data/tools/preview_changes_tool.dart';
import 'package:submersion/features/agent_access/data/tools/query_tool.dart';
import 'package:submersion/features/agent_access/data/tools/revert_operation_tool.dart';
import 'package:submersion/features/agent_access/data/tools/sql_query_tool.dart';
import 'package:submersion/features/agent_access/data/writes/agent_write_services.dart';
import 'package:submersion/features/agent_access/data/writes/write_planner.dart';
import 'package:submersion/features/agent_access/domain/agent_tool.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/planner/data/services/stored_series_results.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';

/// The tools and resources one MCP session exposes.
class AgentToolRegistry {
  AgentToolRegistry({
    required List<AgentTool> tools,
    required List<AgentResource> resources,
  }) : _tools = List.unmodifiable(tools),
       _resources = List.unmodifiable(resources);

  final List<AgentTool> _tools;
  final List<AgentResource> _resources;

  List<AgentTool> get tools => _tools;
  List<AgentResource> get resources => _resources;

  AgentTool toolNamed(String name) {
    for (final tool in _tools) {
      if (tool.name == name) return tool;
    }
    throw AgentToolException(
      AgentToolErrorCode.notFound,
      'No tool named "$name".',
      details: {'tool': name},
    );
  }

  /// Profiles, query, every record, the SQL window for whatever those miss,
  /// the planner, and the write tools. [followOf] reads a logged dive as a
  /// plan following it does, [planCaveat] is the planner's caveat in the
  /// app's language, [prepareQueryCaches] brings the caches of engine
  /// verdicts a query reads up to date before it runs, and [conditions] is
  /// the app's conditions fetch, built on [records] when not given.
  static AgentToolRegistry standard({
    required DiverContextLoader loader,
    required DiverRepository divers,
    required DiverSettingsRepository settings,
    required RecordRepositories records,
    required SqlWindowRunner sql,
    required AgentWriteServices writes,
    required SeriesFollowReader followOf,
    required String Function() planCaveat,
    Future<void> Function(String diverId, Set<String> tables)?
    prepareQueryCaches,
    BulkConditionsService? conditions,
  }) {
    final catalog = RecordCatalog(records);
    final planner = WritePlanner(writes: writes.catalog, records: catalog);
    return AgentToolRegistry(
      tools: [
        ListDiversTool(loader: loader, divers: divers, settings: settings),
        QueryTool(
          loader: loader,
          catalog: catalog,
          prepareCaches: prepareQueryCaches,
        ),
        GetRecordsTool(loader: loader, catalog: catalog),
        ListRecordsTool(loader: loader, catalog: catalog),
        SqlQueryTool(runner: sql),
        ComputePlanTool(
          loader: loader,
          settings: settings,
          followOf: followOf,
          records: records,
          caveat: planCaveat,
        ),
        PreviewChangesTool(
          loader: loader,
          planner: planner,
          store: writes.plans,
          writes: writes.catalog,
        ),
        FetchConditionsTool(
          loader: loader,
          planner: planner,
          store: writes.plans,
          conditions:
              conditions ??
              BulkConditionsService(
                diveRepository: records.dives,
                weatherService: WeatherService(),
              ),
        ),
        ApplyChangesTool(store: writes.plans, applier: writes.applier),
        RevertOperationTool(revert: writes.revert, changeLog: writes.changeLog),
      ],
      resources: [
        QueryLanguageResource(),
        UnitsResource(divers: divers, settings: settings),
        SchemaResource(),
      ],
    );
  }
}
