import 'package:flutter/material.dart';
import 'package:submersion/core/accessibility/app_shortcuts.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/nav_shortcut_pages.dart';

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/notification_service.dart';
import 'package:submersion/features/agent_access/presentation/pages/agent_access_page.dart';
import 'package:submersion/features/buddies/domain/services/buddy_card_codec.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_card_preview_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_swap_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_list_page.dart';
import 'package:submersion/features/cylinder_passports/presentation/pages/foreign_passport_page.dart';
import 'package:submersion/features/cylinder_passports/presentation/pages/passport_page.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_import/presentation/providers/dive_import_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart'
    hide diveProvider;
import 'package:submersion/features/gear_passports/presentation/pages/foreign_gear_page.dart';
import 'package:submersion/features/gear_passports/presentation/pages/gear_passport_page.dart';
import 'package:submersion/features/gear_passports/presentation/utils/gear_routes.dart';
import 'package:submersion/features/import_wizard/data/adapters/healthkit_adapter.dart';
import 'package:submersion/features/import_wizard/presentation/pages/unified_import_wizard.dart';
import 'package:submersion/features/setup_wizard/domain/setup_wizard_models.dart';
import 'package:submersion/features/setup_wizard/presentation/pages/setup_wizard_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_detail_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_group_edit_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_groups_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_edit_routes.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_merge_page.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/documents/presentation/pages/document_detail_page.dart';
import 'package:submersion/features/documents/presentation/pages/document_edit_routes.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_detail_page.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_edit_routes.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_wallet_page.dart';
import 'package:submersion/features/checklists/presentation/pages/checklist_template_edit_page.dart';
import 'package:submersion/features/checklists/presentation/pages/checklist_templates_page.dart';
import 'package:submersion/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart';
import 'package:submersion/features/pre_dive/presentation/pages/pre_dive_sessions_page.dart';
import 'package:submersion/features/pre_dive/presentation/pages/pre_dive_template_edit_page.dart';
import 'package:submersion/features/pre_dive/presentation/pages/pre_dive_templates_page.dart';
import 'package:submersion/features/courses/presentation/pages/course_detail_page.dart';
import 'package:submersion/features/courses/presentation/pages/course_edit_routes.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_set_edit_routes.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_detail_page.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_edit_routes.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_import_page.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_list_page.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_map_page.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/trips/presentation/navigation/open_trip_list.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_page.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_settings_page.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_create_builder.dart';
import 'package:submersion/features/ocr_import/presentation/pages/ocr_scan_page.dart';
import 'package:submersion/features/dive_3d/presentation/pages/compare_dives_3d_page.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_search_providers.dart';
import 'package:submersion/features/dive_log/presentation/pages/profile_editor_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_editor_provider.dart';
import 'package:submersion/features/maps/presentation/pages/dive_activity_map_page.dart';
import 'package:submersion/features/maps/presentation/pages/offline_maps_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_list_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_detail_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_edit_routes.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_merge_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_bulk_edit_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/catalogue_gap_review_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/catalogue_site_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_import_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_map_page.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_list_page.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_map_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_match_review_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_list_page.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/pages/gear_catalogue_review_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_detail_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_edit_routes.dart';
import 'package:submersion/features/cylinder_configs/presentation/pages/cylinder_config_edit_page.dart';
import 'package:submersion/features/cylinder_configs/presentation/pages/cylinder_config_list_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_set_list_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_location_detail_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_location_list_page.dart';
import 'package:submersion/features/equipment/presentation/pages/service_kind_list_page.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_set_detail_page.dart';
import 'package:submersion/features/trips/presentation/pages/trip_list_page.dart';
import 'package:submersion/features/trips/presentation/pages/trip_edit_routes.dart';
import 'package:submersion/features/trips/presentation/pages/trip_cylinder_board_page.dart';
import 'package:submersion/features/trips/presentation/pages/trip_gallery_page.dart';
import 'package:submersion/features/connections/presentation/connections_links.dart';
import 'package:submersion/features/connections/presentation/pages/connections_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_overview_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_page.dart';
import 'package:submersion/features/insights/presentation/pages/records_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_gas_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_progression_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_conditions_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_social_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_geographic_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_marine_life_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_time_patterns_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_equipment_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_observations_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_focus_page.dart';
import 'package:submersion/features/insights/presentation/pages/insights_profile_page.dart';
import 'package:submersion/features/backup/presentation/pages/backup_settings_page.dart';
import 'package:submersion/features/change_log/presentation/pages/change_log_entry_page.dart';
import 'package:submersion/features/change_log/presentation/pages/change_log_page.dart';
import 'package:submersion/features/change_log/presentation/pages/change_log_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/manage_currency_rules_page.dart';
import 'package:submersion/features/settings/presentation/pages/hidden_items_page.dart';
import 'package:submersion/features/settings/presentation/pages/cloud_sync_page.dart';
import 'package:submersion/features/settings/presentation/pages/nearby_pair_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/change_library_connection_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/connect_shared_library_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/library_backups_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/shared_libraries_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/shared_library_members_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/shared_library_page.dart';
import 'package:submersion/features/shared_library/presentation/pages/suggestion_inbox_page.dart';
import 'package:submersion/features/media_store/presentation/pages/photos_videos_page.dart';
import 'package:submersion/features/media_store/presentation/pages/offline_copies_page.dart';
import 'package:submersion/features/media_store/presentation/pages/transfers_page.dart';
import 'package:submersion/features/settings/presentation/pages/connected_accounts_page.dart';
import 'package:submersion/features/settings/presentation/pages/account_detail_page.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/lightroom_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/fix_dive_times_page.dart';
import 'package:submersion/features/settings/presentation/pages/raw_dive_data_page.dart';
import 'package:submersion/features/settings/presentation/pages/repair_database_page.dart';
import 'package:submersion/features/settings/presentation/pages/reparse_dives_page.dart';
import 'package:submersion/features/settings/presentation/pages/link_buddy_names_page.dart';
import 'package:submersion/features/settings/presentation/pages/retype_other_gear_page.dart';
import 'package:submersion/features/settings/presentation/pages/settings_page.dart';
import 'package:submersion/features/settings/presentation/settings_legacy_links.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_shortcuts.dart';
import 'package:submersion/shared/widgets/record_editing/record_sitting_exit_blocker.dart';
import 'package:submersion/features/settings/presentation/pages/appearance_page.dart';
import 'package:submersion/features/settings/presentation/pages/home_appearance_page.dart';
import 'package:submersion/features/settings/presentation/pages/home_key_numbers_page.dart';
import 'package:submersion/features/settings/presentation/pages/column_config_page.dart';
import 'package:submersion/features/settings/presentation/pages/chart_preset_editor_page.dart';
import 'package:submersion/features/settings/presentation/pages/chart_presets_page.dart';
import 'package:submersion/features/settings/presentation/pages/equipment_default_view_page.dart';
import 'package:submersion/features/settings/presentation/pages/profile_metric_colors_page.dart';
import 'package:submersion/features/settings/presentation/pages/currencies_page.dart';
import 'package:submersion/features/settings/presentation/pages/visibility_scales_page.dart';
import 'package:submersion/features/settings/presentation/pages/dive_detail_sections_page.dart';
import 'package:submersion/features/settings/presentation/pages/site_detail_sections_page.dart';
import 'package:submersion/features/settings/presentation/pages/equipment_detail_sections_page.dart';
import 'package:submersion/features/safety/presentation/pages/add_chamber_page.dart';
import 'package:submersion/features/safety/presentation/pages/chambers_directory_page.dart';
import 'package:submersion/features/safety/presentation/pages/incident_edit_page.dart';
import 'package:submersion/features/safety/presentation/pages/cns_otu_page.dart';
import 'package:submersion/features/safety/presentation/pages/no_fly_page.dart';
import 'package:submersion/features/safety/presentation/pages/incidents_list_page.dart';
import 'package:submersion/features/emergency_tag/presentation/pages/emergency_tag_page.dart';
import 'package:submersion/features/safety/presentation/pages/emergency_card_page.dart';
import 'package:submersion/features/settings/presentation/pages/equipment_condition_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/decompression_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/planner_defaults_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/safety_hub_page.dart';
import 'package:submersion/features/settings/presentation/pages/safety_review_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/language_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/nav_customization_page.dart';
import 'package:submersion/features/settings/presentation/pages/theme_gallery_page.dart';
import 'package:submersion/features/settings/presentation/pages/data_tools_page.dart';
import 'package:submersion/features/table_editor/presentation/pages/table_editor_page.dart';
import 'package:submersion/features/settings/presentation/pages/import_options_page.dart';
import 'package:submersion/features/settings/presentation/pages/storage_settings_page.dart';
import 'package:submersion/features/backup/presentation/pages/unrecognized_backups_page.dart';
import 'package:submersion/features/settings/presentation/pages/storage_usage_page.dart';
import 'package:submersion/features/settings/presentation/pages/diver_profile_hub_page.dart';
import 'package:submersion/features/settings/presentation/pages/new_diver_page.dart';
import 'package:submersion/features/settings/presentation/pages/personal_info_edit_page.dart';
import 'package:submersion/features/settings/presentation/pages/emergency_contacts_edit_page.dart';
import 'package:submersion/features/settings/presentation/pages/medical_info_edit_page.dart';
import 'package:submersion/features/settings/presentation/pages/notes_edit_page.dart';
import 'package:submersion/features/settings/presentation/pages/body_weight_edit_page.dart';
import 'package:submersion/features/settings/presentation/pages/prior_experience_edit_page.dart';
import 'package:submersion/features/settings/presentation/pages/debug_log_viewer_page.dart';
import 'package:submersion/features/media/presentation/pages/media_sources_page.dart';
import 'package:submersion/features/media/presentation/pages/network_sources_page.dart';
import 'package:submersion/features/media/presentation/pages/synology_albums_page.dart';
import 'package:submersion/features/settings/presentation/pages/section_appearance_page.dart';
import 'package:submersion/features/settings/presentation/pages/set_up_device_page.dart';
import 'package:submersion/features/transfer/presentation/pages/transfer_page.dart';
import 'package:submersion/features/dive_types/presentation/pages/dive_types_page.dart';
import 'package:submersion/features/site_types/presentation/pages/site_types_page.dart';
import 'package:submersion/features/dive_roles/presentation/pages/dive_roles_page.dart';
import 'package:submersion/features/query/presentation/pages/saved_queries_page.dart';
import 'package:submersion/features/rules/presentation/pages/rule_edit_page.dart';
import 'package:submersion/features/rules/presentation/pages/rule_history_page.dart';
import 'package:submersion/features/rules/presentation/pages/rule_run_page.dart';
import 'package:submersion/features/rules/presentation/pages/rules_page.dart';
import 'package:submersion/features/tank_presets/presentation/pages/tank_presets_page.dart';
import 'package:submersion/features/unit_converter/presentation/pages/unit_converter_page.dart';
import 'package:submersion/features/weight_presets/presentation/pages/weight_preset_editor_page.dart';
import 'package:submersion/features/weight_presets/presentation/pages/weight_presets_page.dart';
import 'package:submersion/features/tank_presets/presentation/pages/tank_preset_edit_page.dart';
import 'package:submersion/features/transmitters/presentation/pages/transmitter_edit_routes.dart';
import 'package:submersion/features/transmitters/presentation/pages/transmitter_item_redirect.dart';
import 'package:submersion/features/transmitters/presentation/pages/transmitter_setup_redirect.dart';
import 'package:submersion/features/transmitters/presentation/pages/transmitters_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_manage_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_page.dart';
import 'package:submersion/features/tags/presentation/pages/tag_manage_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_cover_folder_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_detail_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_edit_routes.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_map_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_practice_page.dart';
import 'package:submersion/features/planner/presentation/pages/plan_chart_fullscreen_page.dart';
import 'package:submersion/features/planning/presentation/pages/planning_page.dart';
import 'package:submersion/features/trim_calculator/presentation/pages/trim_calculator_page.dart';
import 'package:submersion/features/trim_calculator/presentation/trim_calculator_navigation.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_disclaimer_gate.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_align_page.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_detail_page.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_seascape_page.dart';
import 'package:submersion/features/global_search/presentation/pages/global_search_page.dart';
import 'package:submersion/features/gps_log/presentation/pages/gps_track_detail_page.dart';
import 'package:submersion/core/router/global_search_location.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/router/media_documents_locations.dart';
import 'package:submersion/core/router/training_locations.dart';
import 'package:submersion/features/media_documents/presentation/pages/media_documents_page.dart';
import 'package:submersion/features/training/presentation/pages/training_page.dart';
import 'package:submersion/features/training/presentation/reference_topics.dart';
import 'package:submersion/features/tracks/domain/track_kind.dart';
import 'package:submersion/features/tracks/presentation/pages/tracks_map_page.dart';
import 'package:submersion/features/tracks/presentation/pages/tracks_page.dart';
import 'package:submersion/features/weight_planner/presentation/pages/weight_planner_page.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/blender_settings_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_blender_detail_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_blender_page.dart';
import 'package:submersion/features/gas_calculators/presentation/legacy_blender_redirect.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/blender_invoice_archive_detail_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/blender_invoice_archive_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_calculator_detail_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_calculators_page.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/download_connection_selection.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/pages/device_list_page.dart';
import 'package:submersion/features/dive_computer/presentation/pages/dive_computer_item_redirect.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart'
    show diveImportServiceProvider, importTripResolverProvider;
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/data/adapters/divelogs_import_adapter.dart';
import 'package:submersion/features/import_wizard/data/adapters/garmin_cloud_adapter.dart';
import 'package:submersion/features/import_wizard/data/adapters/suunto_cloud_adapter.dart';
import 'package:submersion/features/import_wizard/data/adapters/suunto_file_adapter.dart';
import 'package:submersion/core/services/suunto_cloud/suunto_json_file_reader.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/import_wizard/data/adapters/suunto_buddy_writer.dart';
import 'package:submersion/features/import_wizard/data/adapters/suunto_journal_writer.dart';
import 'package:submersion/features/import_wizard/data/adapters/suunto_route_writer.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:submersion/features/planner/presentation/pages/plan_canvas_page.dart';
import 'package:submersion/features/planner/presentation/pages/plan_compare_page.dart';
import 'package:submersion/features/planning/presentation/pages/planned_dives_page.dart';
import 'package:submersion/features/surface_interval_tool/presentation/pages/surface_interval_tool_page.dart';
import 'package:submersion/features/import_wizard/presentation/pages/universal_import_wizard_route.dart';
import 'package:submersion/features/universal_import/data/services/garmin_device_detector.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/leave_running_import_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/main_scaffold.dart';
import 'package:submersion/features/certification_agencies/presentation/pages/certification_agencies_page.dart';
import 'package:submersion/features/certification_agencies/presentation/pages/certification_agency_edit_page.dart';
import 'package:submersion/features/demo_mode/presentation/demo_sealed_routes.dart';
import 'package:submersion/features/demo_mode/presentation/pages/demo_unavailable_page.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/view_only_routes.dart';
import 'package:submersion/core/router/web_unavailable_routes.dart';
import 'package:submersion/shared/widgets/view_only_page.dart';
import 'package:submersion/core/router/dive_day_location.dart';
import 'package:submersion/core/router/retired_planning_tools.dart';
import 'package:submersion/core/services/window_fullscreen.dart'
    show hasDesktopWindow;
import 'package:submersion/features/dive_day/presentation/dive_day_availability.dart';
import 'package:submersion/features/dive_day/presentation/pages/dive_day_page.dart';
import 'package:submersion/shared/widgets/web_unavailable_page.dart';
import 'package:submersion/features/species_id/presentation/pages/marine_life_identification_page.dart';
import 'package:submersion/features/species_id/presentation/pages/species_review_page.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';

/// Root navigator key, so app-wide modals (e.g. the replaced-library adopt
/// dialog surfaced from the app root) can be shown above the shell.
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Reports when a route is pushed on top of, or popped back to, the Dive
/// Computers section of the Transfer tab (issue #3361), so
/// `AutoConnectController` can pause its passive scan while the discovery
/// wizard, a computer detail page or the download page covers it, and
/// resume when the diver backs out to it again.
///
/// go_router merges `GoRouter.observers` into every `ShellRoute`'s own
/// nested `Navigator` by default (`notifyRootObserver: true`, unchanged
/// here), so this one `RouteObserver` sees pushes/pops for every shell
/// branch, not only the root `Navigator`.
final computersRouteObserver = RouteObserver<ModalRoute<void>>();

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    observers: [computersRouteObserver],
    initialLocation: '/dashboard',
    redirect: (context, state) async {
      // Skip redirect logic during database migration to prevent deadlock
      if (DatabaseService.instance.isMigrating) {
        return null;
      }

      // Demo mode (issue #3708): a sealed screen explains itself instead.
      final sealed = demoRedirect(state.uri.toString());
      if (sealed != null) return sealed;

      // A browser cannot serve the hardware and file-bound screens; a
      // bookmark or deep link to one lands on a page that says so.
      final unavailable = webUnavailableRedirect(
        ref.read(deviceCapabilitiesProvider),
        state.uri.toString(),
      );
      if (unavailable != null) return unavailable;

      // A view-only browser (issue #4165): a screen that changes the logbook
      // says it cannot be used here.
      final viewOnly = viewOnlyRedirect(state.uri.toString());
      if (viewOnly != null) return viewOnly;

      final hasDivers = await ref.read(hasAnyDiversProvider.future);
      final isOnWelcome = state.matchedLocation == '/welcome';

      // If no divers and not already on welcome, redirect to welcome
      if (!hasDivers && !isOnWelcome) {
        // Clear any pending notification to prevent confusion after onboarding
        NotificationService.instance.selectedEquipmentId; // consume and discard
        return '/welcome';
      }

      // Check for notification deep link (reading clears the value). A
      // document reminder's payload opens the document, not equipment.
      final payload = NotificationService.instance.selectedEquipmentId;
      final tapped = payload == null ? null : notificationPayloadRoute(payload);
      if (tapped != null) return tapped;

      // If has divers and on welcome, redirect to dashboard
      if (hasDivers && isOnWelcome) {
        return '/dashboard';
      }

      return null;
    },
    routes: [
      // Welcome/Onboarding route (outside ShellRoute - no bottom nav)
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        builder: (context, state) =>
            const SetupWizardPage(mode: SetupWizardMode.firstRun),
      ),
      // The no-fly page a tap on the iOS widget opens (issue #5255). It can
      // come over any page, and pushing the tabs' own 'noFly' over one that
      // covers the tabs would put the shell in the tree twice.
      GoRoute(
        path: '/no-fly',
        name: 'noFlyLink',
        builder: (context, state) =>
            const PlanningDisclaimerGate(child: NoFlyPage()),
      ),
      ShellRoute(
        builder: (context, state, child) => CallbackShortcuts(
          bindings: AppShortcuts.globalBindings(context),
          child: Focus(
            autofocus: true,
            // Unlock, Save and Cancel for the record page in view (#4527).
            child: RecordEditShortcuts(child: MainScaffold(child: child)),
          ),
        ),
        routes: [
          GoRoute(
            path: demoUnavailableLocation,
            name: 'demoUnavailable',
            builder: (context, state) => DemoUnavailablePage(
              feature: DemoUnavailablePage.featureFromQuery(
                state.uri.queryParameters['feature'],
              ),
            ),
          ),
          GoRoute(
            path: webUnavailableLocation,
            name: 'webUnavailable',
            builder: (context, state) => WebUnavailablePage(
              feature: WebUnavailablePage.featureFromQuery(
                state.uri.queryParameters['feature'],
              ),
            ),
          ),
          GoRoute(
            path: viewOnlyLocation,
            name: 'viewOnly',
            builder: (context, state) => const ViewOnlyPage(),
          ),
          // Dashboard (Home)
          GoRoute(
            path: '/dashboard',
            name: 'dashboard',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const DashboardPage(),
            ),
          ),

          // Nav shortcuts: deep pages promoted to the main nav (#2936).
          navShortcutRoute(),

          // Planning hub and tools, gated behind the safety disclaimer
          // (issue #3120). A plain GoRoute only wraps its own exact-match
          // page: a deep link straight to a leaf route below (deco
          // calculator, a gas calculator, weight/surface-interval/no-fly/
          // CNS-OTU, ...) replaces PlanningPage/GasCalculatorsPage outright
          // and would never reach a gate placed in their build() methods.
          // A ShellRoute around the whole subtree instead wraps whichever
          // leaf matched, so every route under /planning is covered.
          ShellRoute(
            // A pageBuilder, not a builder: a builder-only ShellRoute gets a
            // platform MaterialPage/CupertinoPage in the MainScaffold
            // navigator, so switching to Planning would animate while every
            // other tab switches instantly.
            pageBuilder: (context, state, child) => NoTransitionPage(
              key: state.pageKey,
              child: PlanningDisclaimerGate(child: child),
            ),
            routes: [
              GoRoute(
                path: '/planning',
                name: 'planning',
                // The hub with a removed tool selected (?tool=<id>).
                redirect: (context, state) =>
                    retiredPlanningToolRedirect(state.uri),
                pageBuilder: (context, state) {
                  // The hub is the landing surface on every width; the shell
                  // decides how much width it gets.
                  return NoTransitionPage(
                    key: state.pageKey,
                    child: const PlanningPage(),
                  );
                },
                routes: [
                  GoRoute(
                    path: 'dive-planner',
                    name: 'divePlanner',
                    builder: (context, state) => const PlanCanvasPage(),
                    routes: [
                      GoRoute(
                        path: 'compare',
                        name: 'comparePlans',
                        builder: (context, state) => PlanComparePage(
                          planIds: (state.uri.queryParameters['ids'] ?? '')
                              .split(',')
                              .where((id) => id.isNotEmpty)
                              .toList(),
                        ),
                      ),
                      GoRoute(
                        path: 'chart',
                        name: 'planChart',
                        builder: (context, state) =>
                            const PlanChartFullscreenPage(),
                      ),
                    ],
                  ),
                  // Editing a saved plan is a SIBLING of the new-plan canvas, not a
                  // child. Nesting it under 'dive-planner' made go_router build the
                  // parent PlanCanvasPage() *and* the PlanCanvasPage(planId): since
                  // both read the same shared divePlanNotifierProvider, the first
                  // Back press only revealed the identical parent canvas, forcing a
                  // second press. Declared after the divePlanner subtree so its
                  // static children (compare/chart) still win route matching.
                  GoRoute(
                    path: 'dive-planner/:planId',
                    name: 'editPlan',
                    builder: (context, state) =>
                        PlanCanvasPage(planId: state.pathParameters['planId']),
                  ),
                  GoRoute(
                    path: 'planned-dives',
                    name: 'plannedDives',
                    builder: (context, state) => const PlannedDivesPage(),
                  ),
                  // Removed tools, such as the Deco Calculator (#6135): keep
                  // their old page addresses working.
                  for (final retired in kRetiredPlanningToolLocations.entries)
                    GoRoute(
                      path: retired.key,
                      redirect: (context, state) => retired.value,
                    ),
                  GoRoute(
                    path: 'gas-calculators',
                    name: 'gasCalculators',
                    redirect: (context, state) =>
                        legacyBlenderRedirect(state.uri),
                    builder: (context, state) => const GasCalculatorsPage(),
                    // The calculators are children, not tabs. On a narrow
                    // window each is pushed as its own page; in split view they
                    // ride in ?calc= instead and these routes go unused.
                    routes: [
                      for (final id in kGasCalculatorIds)
                        GoRoute(
                          path: id,
                          builder: (context, state) =>
                              GasCalculatorDetailPage(toolId: id),
                        ),
                    ],
                  ),
                  // The Trimix blender lived under Gas Calculators until it
                  // got a hub of its own (issue #6157). Bookmarks and open
                  // browser tabs still point there.
                  GoRoute(
                    path: 'gas-calculators/$kLegacyBlenderId',
                    redirect: (context, state) =>
                        legacyBlenderRedirect(state.uri),
                    routes: [
                      GoRoute(
                        path: 'invoices',
                        redirect: (context, state) =>
                            legacyBlenderRedirect(state.uri),
                        routes: [
                          GoRoute(
                            path: ':invoiceId',
                            redirect: (context, state) =>
                                legacyBlenderRedirect(state.uri),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: kGasBlenderToolId,
                    name: 'gasBlender',
                    builder: (context, state) => const GasBlenderPage(),
                    routes: [
                      for (final id in kGasBlenderIds)
                        GoRoute(
                          path: id,
                          builder: (context, state) =>
                              GasBlenderDetailPage(toolId: id),
                        ),
                    ],
                  ),
                  // The blender's paid-invoice archive is a SIBLING of the
                  // generated calculator routes above, not a child of the
                  // Trimix entry: that entry is built inside the loop and has
                  // no routes: list of its own to extend.
                  GoRoute(
                    path: '$kGasBlenderToolId/$kTrimixBlenderId/invoices',
                    name: 'blenderInvoiceArchive',
                    builder: (context, state) =>
                        const BlenderInvoiceArchivePage(),
                    routes: [
                      GoRoute(
                        path: ':invoiceId',
                        name: 'blenderInvoiceArchiveDetail',
                        builder: (context, state) =>
                            BlenderInvoiceArchiveDetailPage(
                              invoiceId: state.pathParameters['invoiceId']!,
                            ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'weight-calculator',
                    name: 'weightCalculator',
                    builder: (context, state) => const WeightPlannerPage(),
                  ),
                  // Opened on ?dive= from a dive's Weights and buoyancy card;
                  // without it, on the diver's latest dive.
                  GoRoute(
                    path: kTrimCalculatorToolId,
                    name: 'trimCalculator',
                    builder: (context, state) => TrimCalculatorPage(
                      diveId:
                          state.uri.queryParameters[kTrimCalculatorDiveParam],
                    ),
                  ),
                  GoRoute(
                    path: 'surface-interval',
                    name: 'surfaceInterval',
                    builder: (context, state) =>
                        const SurfaceIntervalToolPage(),
                  ),
                  GoRoute(
                    path: 'no-fly',
                    name: 'noFly',
                    builder: (context, state) => const NoFlyPage(),
                  ),
                  GoRoute(
                    path: 'cns-otu',
                    name: 'cnsOtu',
                    builder: (context, state) => const CnsOtuPage(),
                  ),
                  GoRoute(
                    path: 'unit-converter',
                    name: 'unitConverter',
                    builder: (context, state) => const UnitConverterPage(),
                  ),
                  // The GPS logger moved into the Tracks area; keep old deep
                  // links working.
                  GoRoute(
                    path: 'gps-logger',
                    redirect: (context, state) => kTracksLocation,
                  ),
                ],
              ),
            ],
          ),

          // Dive Log
          GoRoute(
            path: '/dives',
            name: 'dives',
            // A dive's sitting in the list pane, or on a page pushed above
            // it, is asked about before a tab or a link goes (issue #4527).
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              // Set when openDiveList pushed this list: what to put back
              // when it goes away (#3292).
              child: DiveListPage(
                returnTo: switch (state.extra) {
                  final DiveListReturn r => r,
                  _ => null,
                },
              ),
            ),
            routes: [
              GoRoute(
                path: 'activity',
                name: 'diveActivity',
                builder: (context, state) => const DiveActivityMapPage(),
              ),
              GoRoute(
                path: 'new',
                name: 'newDive',
                // A new dive with something entered asks before a `go`
                // leaves it, as a dive's sitting does (issue #4527, plan 8).
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => newDivePage(state),
              ),
              GoRoute(
                path: 'scan',
                name: 'scanPaperLog',
                builder: (context, state) => const OcrScanPage(),
              ),
              GoRoute(
                path: 'search',
                name: 'diveSearch',
                // Advanced Search became the Refine panel (#2773): an old
                // link or bookmark lands on the dive list with its search
                // row open.
                redirect: redirectRetiredDiveSearch,
              ),
              GoRoute(
                path: 'match-sites',
                name: 'siteMatchReview',
                builder: (context, state) {
                  final ids = (state.extra as List<dynamic>?)?.cast<String>();
                  return SiteMatchReviewPage(
                    diveIds: ids,
                    diverId: state
                        .uri
                        .queryParameters[SiteMatchReviewPage.diverQueryKey],
                  );
                },
              ),
              GoRoute(
                path: 'bulk-edit',
                name: 'bulkEditDives',
                redirect: (context, state) {
                  final ids = (state.extra as List<dynamic>?)?.cast<String>();
                  // No ids (deep link / manual nav) means there is nothing to
                  // bulk edit; send the user back to the dive list rather than
                  // landing on what looks like the new-dive form.
                  return (ids == null || ids.isEmpty) ? '/dives' : null;
                },
                builder: (context, state) {
                  final ids =
                      (state.extra as List<dynamic>?)?.cast<String>() ??
                      const <String>[];
                  return BulkDiveEditPage(
                    diveIds: ids,
                    popOnSave: state.uri.queryParameters['return'] == 'pop',
                  );
                },
              ),
              GoRoute(
                path: 'compare-3d',
                name: 'compareDives3d',
                redirect: (context, state) {
                  final ids = (state.extra as List<dynamic>?)?.cast<String>();
                  // Needs at least two dives; otherwise there is nothing to
                  // compare, so bounce back to the dive list.
                  return (ids == null || ids.length < 2) ? '/dives' : null;
                },
                builder: (context, state) {
                  final ids =
                      (state.extra as List<dynamic>?)?.cast<String>() ??
                      const <String>[];
                  return CompareDives3dPage(diveIds: ids);
                },
              ),
              GoRoute(
                path: 'quality',
                name: 'dataQuality',
                builder: (context, state) => DataQualityInboxPage(
                  filterDiveId: state.uri.queryParameters['dive'],
                ),
              ),
              GoRoute(
                path: 'explore',
                name: 'explore',
                // Explore is Ask in the search row now (#2773).
                redirect: redirectRetiredDiveSearch,
              ),
              GoRoute(
                path: ':diveId',
                name: 'diveDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => DiveDetailPage(
                  diveId: state.pathParameters['diveId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editDive',
                    redirect: (context, state) =>
                        '/dives/${state.pathParameters['diveId']}?mode=edit',
                  ),
                  GoRoute(
                    path: 'edit-profile',
                    name: 'editProfile',
                    builder: (context, state) {
                      EditorMode? initialMode;
                      final modeParam = state.uri.queryParameters['mode'];
                      if (modeParam != null) {
                        try {
                          initialMode = EditorMode.values.byName(modeParam);
                        } on ArgumentError {
                          // Ignore invalid mode values from deep links
                        }
                      }
                      return ProfileEditorPage(
                        diveId: state.pathParameters['diveId']!,
                        initialMode: initialMode,
                        sourceId: state.uri.queryParameters['sourceId'],
                      );
                    },
                  ),
                ],
              ),
            ],
          ),

          // Dive Sites
          GoRoute(
            path: '/sites',
            name: 'sites',
            // A site's sitting, or one on a page pushed above the list, is
            // asked about before a tab or a link goes (issue #4527).
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const SiteListPage(),
            ),
            routes: [
              GoRoute(
                path: 'map',
                name: 'sitesMap',
                builder: (context, state) => SiteMapPage(
                  initialSiteId: state.uri.queryParameters['site'],
                  initialScape3d: state.uri.queryParameters['scape'] == '3d',
                ),
              ),
              GoRoute(
                path: 'import',
                name: 'importSite',
                builder: (context, state) => SiteImportPage(
                  initialQuery: state.uri.queryParameters['q'],
                ),
              ),
              GoRoute(
                path: 'new',
                name: 'newSite',
                // A new site with something entered asks before a `go`
                // leaves it (issue #4527, plan 6).
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => newSitePage(
                  state.extra,
                  duplicateOfId: state.uri.queryParameters['duplicateOf'],
                ),
              ),
              GoRoute(
                path: 'catalogue-review',
                name: 'siteCatalogueReview',
                builder: (context, state) => const CatalogueGapReviewPage(),
              ),
              // Edit the checked sites together (issue #1973). A reload or a
              // bookmark hands it no sites: the list.
              GoRoute(
                path: 'bulk-edit',
                name: 'bulkEditSites',
                redirect: (context, state) {
                  final ids = (state.extra as List<dynamic>?)?.cast<String>();
                  return (ids == null || ids.isEmpty) ? '/sites' : null;
                },
                builder: (context, state) => SiteBulkEditPage(
                  siteIds:
                      (state.extra as List<dynamic>?)?.cast<String>() ??
                      const <String>[],
                ),
              ),
              GoRoute(
                path: 'merge',
                name: 'mergeSite',
                // A reload or a bookmark hands it no sites: the list.
                redirect: siteMergeRedirect,
                builder: (context, state) =>
                    SiteMergePage(siteIds: siteMergeIds(state.extra)),
              ),
              // A built-in catalogue record's own page. Before ':siteId',
              // which would otherwise read "catalogue" as a site id.
              GoRoute(
                path: 'catalogue/:catalogueId',
                name: 'catalogueSite',
                builder: (context, state) => CatalogueSitePage(
                  catalogueId: state.pathParameters['catalogueId']!,
                ),
              ),
              // The 3D lake map (issue #5327), built behind the LAKE_MAP
              // flag and never in a browser. Before ':siteId', which would
              // otherwise read "lakes" as a site id.
              GoRoute(
                path: 'lakes',
                name: 'lakeList',
                redirect: (context, state) =>
                    lakeMapOffered ? null : '/sites/map',
                builder: (context, state) => const LakeListPage(),
                routes: [
                  GoRoute(
                    path: ':waterId',
                    name: 'lakeMap',
                    builder: (context, state) => LakeMapPage(
                      waterId: state.pathParameters['waterId']!,
                      focusSiteId: state.uri.queryParameters['site'],
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: ':siteId',
                name: 'siteDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => SiteDetailPage(
                  siteId: state.pathParameters['siteId']!,
                  // The old edit address opens the page unlocked
                  // (issue #4527, phase 2).
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editSite',
                    // The old edit address, `?suggest=1` too, opens the
                    // site page unlocked (issue #4527, phase 2).
                    redirect: siteEditRedirect,
                  ),
                ],
              ),
            ],
          ),

          // Equipment
          GoRoute(
            path: '/equipment',
            name: 'equipment',
            // A sitting in the gear or sets pane, or on a page pushed above
            // it, is asked about before a tab or a link goes (issue #4527).
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const EquipmentListPage(),
            ),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newEquipment',
                onExit: confirmLeaveRecordSitting,
                // The item page opened on a new item or a clone (issue #4527,
                // plan 11).
                builder: (context, state) =>
                    newGearItemPage(state.uri.queryParameters),
              ),
              GoRoute(
                path: 'sets',
                name: 'equipmentSets',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => const EquipmentSetListPage(),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'newEquipmentSet',
                    onExit: confirmLeaveRecordSitting,
                    // The set page opened on a new set or a set page's Clone
                    // (issues #2156, #4527).
                    builder: (context, state) => newEquipmentSetPage(
                      cloneFromId: state.uri.queryParameters['cloneFrom'],
                    ),
                  ),
                  GoRoute(
                    path: ':setId',
                    name: 'equipmentSetDetail',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => EquipmentSetDetailPage(
                      setId: state.pathParameters['setId']!,
                      // The old edit address opens the page unlocked
                      // (issue #4527, phase 3).
                      openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                    ),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        name: 'editEquipmentSet',
                        // The old address opens the page unlocked (issue
                        // #4527).
                        redirect: equipmentSetEditRedirect,
                      ),
                    ],
                  ),
                ],
              ),
              GoRoute(
                path: 'service-types',
                name: 'manageServiceTypes',
                // The service record dialog links here and is shown with
                // showDialog (root navigator by default); on the shell's
                // nested navigator this page would open behind that dialog.
                parentNavigatorKey: rootNavigatorKey,
                builder: (context, state) => const ServiceKindListPage(),
              ),
              // Settings > Manage > Locations (v268). Before the
              // ':equipmentId' catch-all, like service-types.
              GoRoute(
                path: 'locations',
                name: 'manageEquipmentLocations',
                parentNavigatorKey: rootNavigatorKey,
                builder: (context, state) => const EquipmentLocationListPage(),
                routes: [
                  GoRoute(
                    path: ':locationId',
                    name: 'equipmentLocationDetail',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => EquipmentLocationDetailPage(
                      locationId: state.pathParameters['locationId']!,
                    ),
                  ),
                ],
              ),
              // Must precede the ':equipmentId' catch-all below, which would
              // otherwise swallow 'cylinder-configs' as an equipment id.
              GoRoute(
                path: 'cylinder-configs',
                name: 'cylinderConfigs',
                builder: (context, state) => const CylinderConfigListPage(),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'newCylinderConfig',
                    // An editor with no read page (issue #4527, phase 4).
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => CylinderConfigEditPage(
                      equipmentId: state.uri.queryParameters['equipmentId'],
                    ),
                  ),
                  GoRoute(
                    path: ':configId',
                    name: 'cylinderConfigEdit',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => CylinderConfigEditPage(
                      configId: state.pathParameters['configId'],
                    ),
                  ),
                ],
              ),
              // The equipment catalogue browser, a model's page and Compare
              // (issue #5301). Before ':equipmentId' so 'catalogue' is never
              // read as an id.
              ...catalogueBrowserRoutes(),
              // Existing gear checked against the equipment catalogue (issue
              // #5196). Before ':equipmentId' so it is never read as an id.
              GoRoute(
                path: 'catalogue-review',
                name: 'gearCatalogueReview',
                builder: (context, state) => const GearCatalogueReviewPage(),
              ),
              // A scanned cylinder tag the diver does not hold (issue #2335).
              // Before ':equipmentId' so 'tag' is never read as an id.
              GoRoute(
                path: 'tag',
                name: 'foreignPassport',
                builder: (context, state) => ForeignPassportPage(
                  tag: foreignTagFromQuery(state.uri.queryParameters['t']),
                ),
              ),
              // A scanned gear tag the diver does not hold (issue #2652).
              // Before ':equipmentId' so 'gear-tag' is never read as an id.
              GoRoute(
                path: 'gear-tag',
                name: 'foreignGearTag',
                builder: (context, state) =>
                    ForeignGearPage.fromQuery(state.uri.queryParameters['t']),
              ),
              GoRoute(
                path: ':equipmentId',
                name: 'equipmentDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => EquipmentDetailPage(
                  equipmentId: state.pathParameters['equipmentId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editEquipment',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: gearItemEditRedirect,
                  ),
                  GoRoute(
                    path: 'passport',
                    name: 'equipmentPassport',
                    // A satellite of the item: it may hold a sitting.
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => PassportPage(
                      equipmentId: state.pathParameters['equipmentId']!,
                      scannedTag: scannedTagFrom(state.extra),
                    ),
                  ),
                  ...transmitterEditRoutes(),
                  // Any other gear's tag page (issue #2652).
                  GoRoute(
                    path: 'gear-passport',
                    name: 'gearPassport',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => GearPassportPage(
                      equipmentId: state.pathParameters['equipmentId']!,
                      scannedTag: scannedGearTagFrom(state.extra),
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Buddies
          GoRoute(
            path: '/buddies',
            name: 'buddies',
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const BuddyListPage(),
            ),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newBuddy',
                // Bulk dive editing opens the buddy picker inside a
                // showDialog (root navigator by default); "Add New Buddy"
                // must land on that same root navigator or it renders
                // underneath the still-open dialog/bottom sheet instead of
                // in the foreground (see app_router_test.dart and
                // buddy_picker_navigation_render_test.dart).
                parentNavigatorKey: rootNavigatorKey,
                onExit: confirmLeaveRecordSitting,
                // The buddy page opened on a new buddy (issue #4527, plan 11).
                builder: (context, state) => newBuddyPage(state.extra),
              ),
              GoRoute(
                path: 'merge',
                name: 'mergeBuddy',
                // Fewer than two buddies is nothing to merge: the list.
                redirect: buddyMergeRedirect,
                builder: (context, state) =>
                    BuddyMergePage(buddyIds: buddyMergeIds(state.extra)),
              ),
              GoRoute(
                path: 'swap',
                name: 'buddySwap',
                builder: (context, state) => const BuddySwapPage(),
              ),
              GoRoute(
                path: 'card',
                name: 'buddyCardPreview',
                // A card can arrive from anywhere (a link, a file, a tap):
                // on the root navigator it opens over whatever is showing.
                parentNavigatorKey: rootNavigatorKey,
                // Restored or typed without its card, there is nothing to
                // preview.
                redirect: (context, state) =>
                    state.extra is BuddyCardDecoded ? null : '/buddies',
                builder: (context, state) => BuddyCardPreviewPage(
                  decoded: state.extra! as BuddyCardDecoded,
                ),
              ),
              // Buddy groups (issue #5814), before :buddyId so "groups" is
              // never read as a buddy id.
              GoRoute(
                path: 'groups',
                name: 'buddyGroups',
                builder: (context, state) => const BuddyGroupsPage(),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'newBuddyGroup',
                    builder: (context, state) => const BuddyGroupEditPage(),
                  ),
                  GoRoute(
                    path: ':groupId',
                    name: 'buddyGroup',
                    builder: (context, state) => BuddyGroupEditPage(
                      groupId: state.pathParameters['groupId'],
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: ':buddyId',
                name: 'buddyDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => BuddyDetailPage(
                  buddyId: state.pathParameters['buddyId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editBuddy',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: buddyEditRedirect,
                  ),
                ],
              ),
            ],
          ),

          // Training is the nav entry for the Certifications and Courses
          // tabs (#3437); its own address opens Certifications.
          GoRoute(
            path: kTrainingLocation,
            redirect: (_, _) => TrainingTab.certifications.path,
          ),

          // Certifications
          GoRoute(
            path: '/certifications',
            name: 'certifications',
            onExit: confirmLeaveRecordSitting,
            // Both Training tabs build one host under one page key, so it
            // stays mounted across a switch (#3437).
            pageBuilder: (context, state) => trainingHostPage(
              const TrainingPage(tab: TrainingTab.certifications),
            ),
            routes: [
              GoRoute(
                path: 'wallet',
                name: 'certificationWallet',
                builder: (context, state) => const CertificationWalletPage(),
              ),
              GoRoute(
                path: 'new',
                name: 'newCertification',
                onExit: confirmLeaveRecordSitting,
                // The certification page opened on a new certification (issue
                // #4527, plan 11).
                builder: (context, state) => newCertificationPage(),
              ),
              GoRoute(
                path: ':certificationId',
                name: 'certificationDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => CertificationDetailPage(
                  certificationId: state.pathParameters['certificationId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editCertification',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: certificationEditRedirect,
                  ),
                ],
              ),
            ],
          ),

          // Documents (issue #2613), merged with Media into two tabs of one
          // host (#3631), the way Training merged Certifications and
          // Courses (#3437).
          GoRoute(
            path: '/documents',
            name: 'documents',
            onExit: confirmLeaveRecordSitting,
            // Documents' filters (type/filter/owner/tag) are not read from
            // this route's state: the shared host also rebuilds for /media,
            // which carries none of them. The host hands each tab its own
            // cached query instead.
            pageBuilder: (context, state) => mediaDocumentsHostPage(
              const MediaDocumentsPage(tab: MediaDocumentsTab.documents),
            ),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newDocument',
                onExit: confirmLeaveRecordSitting,
                // The document page opened on a new document (issue #4527, plan
                // 11).
                builder: (context, state) =>
                    newDocumentPage(state.uri.queryParameters),
              ),
              GoRoute(
                path: ':documentId',
                name: 'documentDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => DocumentDetailPage(
                  documentId: state.pathParameters['documentId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editDocument',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: documentEditRedirect,
                  ),
                ],
              ),
            ],
          ),

          // Training Courses, the second Training tab
          GoRoute(
            path: '/courses',
            name: 'courses',
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) =>
                trainingHostPage(const TrainingPage(tab: TrainingTab.courses)),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newCourse',
                onExit: confirmLeaveRecordSitting,
                // The course page opened on a new course (issue #4527, plan
                // 11).
                builder: (context, state) => newCoursePage(),
              ),
              GoRoute(
                path: ':courseId',
                name: 'courseDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => CourseDetailPage(
                  courseId: state.pathParameters['courseId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editCourse',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: courseEditRedirect,
                  ),
                ],
              ),
            ],
          ),

          // Training Reference, the reference topics such as hand signals
          // (#5864). Read-only: no records, so no leave guard. Each topic
          // opens at its own address under the tab's, as a phone shows it.
          GoRoute(
            path: '/reference',
            name: 'reference',
            pageBuilder: (context, state) => trainingHostPage(
              const TrainingPage(tab: TrainingTab.reference),
            ),
            routes: [referenceTopicRoute()],
          ),

          // Dive Centers
          GoRoute(
            path: '/dive-centers',
            name: 'diveCenters',
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const DiveCenterListPage(),
            ),
            routes: [
              GoRoute(
                path: 'map',
                name: 'diveCentersMap',
                builder: (context, state) => const DiveCenterMapPage(),
              ),
              GoRoute(
                path: 'import',
                name: 'importDiveCenter',
                builder: (context, state) => const DiveCenterImportPage(),
              ),
              GoRoute(
                path: 'new',
                name: 'newDiveCenter',
                onExit: confirmLeaveRecordSitting,
                // The centre page opened on a new centre (issue #4527, plan
                // 11).
                builder: (context, state) => newDiveCenterPage(),
              ),
              GoRoute(
                path: ':centerId',
                name: 'diveCenterDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => DiveCenterDetailPage(
                  centerId: state.pathParameters['centerId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editDiveCenter',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: diveCenterEditRedirect,
                  ),
                ],
              ),
            ],
          ),

          // Trips
          GoRoute(
            path: '/trips',
            name: 'trips',
            // A trip pane's sitting asks before the list goes (issue #4527).
            onExit: confirmLeaveRecordSitting,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              // Set when openTripList pushed this list: what to put back
              // when it goes away (#3350).
              child: TripListPage(
                returnTo: switch (state.extra) {
                  final TripListReturn r => r,
                  _ => null,
                },
              ),
            ),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newTrip',
                onExit: confirmLeaveRecordSitting,
                // Selected dives can arrive as a prefilled draft (#3658). The
                // trip page opened on a new trip (issue #4527).
                builder: (context, state) => newTripPage(state.extra),
              ),
              GoRoute(
                path: ':tripId',
                name: 'tripDetail',
                onExit: confirmLeaveRecordSitting,
                builder: tripDetailRoutePage,
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editTrip',
                    // The old address opens the page unlocked (issue #4527).
                    redirect: tripEditRedirect,
                  ),
                  GoRoute(
                    path: 'gallery',
                    name: 'tripGallery',
                    builder: (context, state) => TripGalleryPage(
                      tripId: state.pathParameters['tripId']!,
                      initialMediaId: state.uri.queryParameters['mediaId'],
                    ),
                  ),
                  GoRoute(
                    path: 'cylinders',
                    name: 'tripCylinders',
                    // The board has a lock of its own (issue #4527): leaving
                    // its own sitting asks first.
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => TripCylinderBoardPage(
                      tripId: state.pathParameters['tripId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Media section (DAM console), merged with Documents into two
          // tabs of one host (#3631).
          GoRoute(
            path: '/media',
            name: 'media',
            pageBuilder: (context, state) => mediaDocumentsHostPage(
              const MediaDocumentsPage(tab: MediaDocumentsTab.media),
            ),
          ),

          // Insights
          GoRoute(
            path: '/insights',
            name: 'insights',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const InsightsPage(),
            ),
            routes: [
              GoRoute(
                path: 'overview',
                name: 'insightsOverview',
                builder: (context, state) => const InsightsOverviewPage(),
              ),
              GoRoute(
                path: 'gas',
                name: 'insightsGas',
                builder: (context, state) => const InsightsGasPage(),
              ),
              GoRoute(
                path: 'progression',
                name: 'insightsProgression',
                builder: (context, state) => const InsightsProgressionPage(),
              ),
              GoRoute(
                path: 'conditions',
                name: 'insightsConditions',
                builder: (context, state) => const InsightsConditionsPage(),
              ),
              GoRoute(
                path: 'social',
                name: 'insightsSocial',
                builder: (context, state) => const InsightsSocialPage(),
              ),
              GoRoute(
                path: 'geographic',
                name: 'insightsGeographic',
                builder: (context, state) => const InsightsGeographicPage(),
              ),
              GoRoute(
                path: 'map',
                name: 'insightsMap',
                builder: (context, state) => const InsightsMapPage(),
              ),
              GoRoute(
                path: 'marine-life',
                name: 'insightsMarineLife',
                builder: (context, state) => const InsightsMarineLifePage(),
              ),
              GoRoute(
                path: 'time-patterns',
                name: 'insightsTimePatterns',
                builder: (context, state) => const InsightsTimePatternsPage(),
              ),
              GoRoute(
                path: 'equipment',
                name: 'insightsEquipment',
                builder: (context, state) => const InsightsEquipmentPage(),
              ),
              GoRoute(
                path: 'profile',
                name: 'insightsProfile',
                builder: (context, state) => const InsightsProfilePage(),
              ),
              GoRoute(
                path: 'observations',
                name: 'insightsObservations',
                builder: (context, state) => const InsightsObservationsPage(),
              ),
              GoRoute(
                path: 'focus',
                name: 'insightsFocus',
                builder: (context, state) => const InsightsFocusPage(),
              ),
              // Connections opens from Insights as its own full page.
              GoRoute(
                path: kConnectionsSegment,
                name: 'connections',
                builder: (context, state) => ConnectionsPage(
                  args: ConnectionsRouteArgs.fromQuery(
                    state.uri.queryParameters,
                  ),
                ),
              ),
            ],
          ),

          // Connections moved under Insights; links saved before the move
          // (and phase 1 deep links) still land there.
          GoRoute(
            path: '/connections',
            redirect: (context, state) => connectionsLegacyRedirect(state.uri),
          ),

          // Records
          GoRoute(
            path: '/records',
            name: 'records',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const RecordsPage(),
            ),
          ),

          // Transfer (Import/Export/Dive Computers)
          GoRoute(
            path: '/transfer',
            name: 'transfer',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const TransferPage(),
            ),
            routes: [
              GoRoute(
                path: 'import-wizard',
                name: 'universalImport',
                onExit: confirmLeaveRunningImport,
                // The Garmin download is a desktop import: a browser or a
                // phone handed its location opens the plain file import.
                builder: (context, state) => UniversalImportWizardRoute(
                  garminImport: GarminDeviceDetector.isSupportedPlatform
                      ? UniversalImportWizardRoute.garminImportFrom(state.uri)
                      : null,
                ),
              ),
              GoRoute(
                path: 'import-cloud/suunto',
                name: 'importFromCloudSuunto',
                onExit: confirmLeaveRunningImport,
                builder: (context, state) =>
                    const _SuuntoCloudImportWizardRoute(),
              ),
              GoRoute(
                path: 'import-file/suunto',
                name: 'importFromFileSuunto',
                onExit: confirmLeaveRunningImport,
                builder: (context, state) => _SuuntoFileImportWizardRoute(
                  initialFiles: state.extra is List<SuuntoJsonFile>
                      ? state.extra! as List<SuuntoJsonFile>
                      : const [],
                ),
              ),
              GoRoute(
                path: 'import-cloud/garmin',
                name: 'importFromCloudGarmin',
                onExit: confirmLeaveRunningImport,
                builder: (context, state) =>
                    const _GarminCloudImportWizardRoute(),
              ),
              GoRoute(
                path: 'import-cloud/divelogs',
                name: 'importFromCloudDivelogs',
                onExit: confirmLeaveRunningImport,
                builder: (context, state) => const _DivelogsImportWizardRoute(),
              ),
            ],
          ),

          // Tracks: GPS surface tracks and underwater tracks in one area
          // (spec 2026-10-02-tracks-navigation-consolidation-design.md).
          // Every page is a top-level SIBLING of /tracks, never a child:
          // go_router builds one page per matched segment, and /tracks has
          // its own pageBuilder, so nesting stacked the landing page under a
          // detail pushed from a dive and needed two Back presses. Static
          // paths are declared before parameterised ones so 'map' is not
          // swallowed by ':id'.
          GoRoute(
            path: kTracksLocation,
            name: 'tracks',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: TracksPage(
                initialKind: TrackKindFilter.fromQuery(
                  state.uri.queryParameters['kind'],
                ),
              ),
            ),
          ),
          // Dive day (issue #6052): the day at the site on one big-button
          // page. A page of the shell, like the dive, the dive computers
          // and the new-site page it opens: pushed from a page outside the
          // shell, each of those would need a second copy of the shell,
          // which the Navigator refuses.
          GoRoute(
            path: kDiveDayLocation,
            name: 'diveDay',
            redirect: (context, state) =>
                diveDayRedirect(ref.read(deviceCapabilitiesProvider)),
            builder: (context, state) => const DiveDayPage(),
          ),
          GoRoute(
            path: kTracksMapLocation,
            name: 'tracksMap',
            builder: (context, state) => const TracksMapPage(),
          ),
          GoRoute(
            path: '$kTracksLocation/gps/:id',
            name: 'gpsTrackDetail',
            onExit: confirmLeaveRecordSitting,
            builder: (context, state) =>
                GpsTrackDetailPage(trackId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '$kTracksLocation/underwater/:id',
            name: 'underwaterTrackDetail',
            onExit: confirmLeaveRecordSitting,
            builder: (context, state) =>
                NavTrackDetailPage(trackId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '$kTracksLocation/underwater/:id/align',
            name: 'underwaterTrackAlign',
            onExit: confirmLeaveRecordSitting,
            builder: (context, state) =>
                NavTrackAlignPage(routeId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '$kTracksLocation/underwater/:id/3d',
            name: 'underwaterTrackSeascape',
            builder: (context, state) =>
                NavTrackSeascapePage(trackId: state.pathParameters['id']!),
          ),

          // Locations from before the Tracks area, kept so stale links (a
          // bookmark, an older synced build's deep link) still land.
          GoRoute(
            path: '/gps-log',
            redirect: (context, state) => kTracksLocation,
          ),
          GoRoute(
            path: '/gps-log/map',
            redirect: (context, state) => kTracksMapLocation,
          ),
          GoRoute(
            path: '/gps-log/:id',
            redirect: (context, state) =>
                gpsTrackLocation(state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/nav-routes',
            redirect: (context, state) => kUnderwaterTracksLocation,
          ),
          GoRoute(
            path: '/nav-routes/:id',
            redirect: (context, state) =>
                underwaterTrackLocation(state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/nav-routes/:id/align',
            redirect: (context, state) =>
                underwaterTrackAlignLocation(state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/nav-routes/:id/3d',
            redirect: (context, state) =>
                underwaterTrackSeascapeLocation(state.pathParameters['id']!),
          ),

          // Near-miss incident log (entry point: Settings > Diver Profile)
          GoRoute(
            path: '/incidents',
            name: 'incidents',
            builder: (context, state) => const IncidentsListPage(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'incidentNew',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => IncidentEditPage(
                  diveId: state.uri.queryParameters['diveId'],
                  observationId: state.uri.queryParameters['observationId'],
                ),
              ),
              GoRoute(
                path: ':incidentId',
                name: 'incidentEdit',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => IncidentEditPage(
                  incidentId: state.pathParameters['incidentId'],
                ),
              ),
            ],
          ),

          // Settings
          GoRoute(
            path: '/settings',
            name: 'settings',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const SettingsPage(),
            ),
            routes: [
              // Shared detail route for settings sections that have no
              // dedicated page of their own (About, Units, Data, ...).
              // Deliberately a child route with a plain builder: go_router
              // then wraps it in the platform-adaptive MaterialPage, so these
              // sections slide in exactly like '/settings/appearance'.
              // Rendering them by re-matching '/settings?selected=<id>'
              // instead reused this route's NoTransitionPage and made them
              // appear instantly.
              GoRoute(
                path: 'section/:sectionId',
                name: 'settingsSection',
                // Sections that render a full page of their own would get a
                // second app bar from the wrapper, so send deep links to the
                // dedicated route. Returns null for genuine section content,
                // which belongs in the wrapper. The old Decompression section
                // opens by the window's width when the link is followed: the
                // Safety pane on a master-detail window, its own page on a
                // phone. Read once, never tracked (settingsSectionRedirect).
                redirect: settingsSectionRedirect,
                builder: (context, state) => SettingsSectionDetailPage(
                  sectionId: state.pathParameters['sectionId']!,
                ),
              ),
              GoRoute(
                path: 'change-log',
                name: 'changeLog',
                builder: (context, state) => ChangeLogPage(
                  rootTable: state.uri.queryParameters['rootTable'],
                  rootId: state.uri.queryParameters['rootId'],
                ),
                routes: [
                  GoRoute(
                    path: 'settings',
                    name: 'changeLogSettings',
                    builder: (context, state) => const ChangeLogSettingsPage(),
                  ),
                  GoRoute(
                    path: ':id',
                    name: 'changeLogEntry',
                    builder: (context, state) => ChangeLogEntryPage(
                      operationId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: 'storage',
                name: 'storageSettings',
                builder: (context, state) => const StorageSettingsPage(),
              ),
              GoRoute(
                path: 'setup',
                name: 'setUpDevice',
                builder: (context, state) => SetUpDevicePage.fromUri(state.uri),
              ),
              GoRoute(
                path: 'import-options',
                name: 'importOptions',
                builder: (context, state) => const ImportOptionsPage(),
              ),
              GoRoute(
                path: 'data-tools',
                name: 'dataTools',
                builder: (context, state) => const DataToolsPage(),
              ),
              GoRoute(
                path: 'agent-access',
                name: 'agentAccess',
                builder: (context, state) => const AgentAccessPage(),
              ),
              GoRoute(
                path: 'storage-usage',
                name: 'storageUsage',
                builder: (context, state) => const StorageUsagePage(),
                routes: [
                  GoRoute(
                    path: 'unrecognized-backups',
                    name: 'unrecognizedBackups',
                    builder: (context, state) =>
                        const UnrecognizedBackupsPage(),
                  ),
                ],
              ),
              GoRoute(
                path: 'data-quality',
                name: 'dataQualitySettings',
                builder: (context, state) => const DataQualitySettingsPage(),
              ),
              GoRoute(
                path: 'table-editor',
                name: 'tableEditor',
                onExit: confirmLeaveTableEditor,
                builder: (context, state) => const TableEditorPage(),
              ),
              GoRoute(
                path: 'appearance',
                name: 'appearance',
                builder: (context, state) => const AppearancePage(),
                routes: [
                  GoRoute(
                    path: 'home',
                    name: 'appearanceHome',
                    builder: (context, state) => const HomeAppearancePage(),
                    routes: [
                      GoRoute(
                        path: 'key-numbers',
                        name: 'appearanceHomeKeyNumbers',
                        builder: (context, state) => const HomeKeyNumbersPage(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'navigation',
                    name: 'navCustomization',
                    builder: (context, state) => const NavCustomizationPage(),
                  ),
                  GoRoute(
                    path: 'column-config',
                    name: 'columnConfig',
                    builder: (context, state) => ColumnConfigPage(
                      initialSection: state.uri.queryParameters['section'],
                    ),
                  ),
                  GoRoute(
                    path: 'dives',
                    name: 'appearanceDives',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'dives'),
                  ),
                  GoRoute(
                    path: 'sites',
                    name: 'appearanceSites',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'sites'),
                  ),
                  GoRoute(
                    path: 'buddies',
                    name: 'appearanceBuddies',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'buddies'),
                  ),
                  GoRoute(
                    path: 'trips',
                    name: 'appearanceTrips',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'trips'),
                  ),
                  GoRoute(
                    path: 'equipment',
                    name: 'appearanceEquipment',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'equipment'),
                  ),
                  GoRoute(
                    path: 'dive-centers',
                    name: 'appearanceDiveCenters',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'diveCenters'),
                  ),
                  GoRoute(
                    path: 'certifications',
                    name: 'appearanceCertifications',
                    builder: (context, state) => const SectionAppearancePage(
                      sectionKey: 'certifications',
                    ),
                  ),
                  GoRoute(
                    path: 'courses',
                    name: 'appearanceCourses',
                    builder: (context, state) =>
                        const SectionAppearancePage(sectionKey: 'courses'),
                  ),
                ],
              ),
              GoRoute(
                path: 'currencies',
                name: 'currencySettings',
                builder: (context, state) => const CurrenciesPage(),
              ),
              GoRoute(
                path: 'dive-detail-sections',
                name: 'diveDetailSections',
                builder: (context, state) => const DiveDetailSectionsPage(),
              ),
              GoRoute(
                path: 'site-detail-sections',
                name: 'siteDetailSections',
                builder: (context, state) => const SiteDetailSectionsPage(),
              ),
              GoRoute(
                path: 'equipment-detail-sections',
                name: 'equipmentDetailSections',
                builder: (context, state) =>
                    const EquipmentDetailSectionsPage(),
              ),
              GoRoute(
                path: 'safety',
                name: 'safetySettings',
                builder: (context, state) => const SafetyHubPage(),
                routes: [
                  GoRoute(
                    path: 'review',
                    name: 'safetyReviewSettings',
                    builder: (context, state) =>
                        const SafetyReviewSettingsPage(),
                  ),
                  GoRoute(
                    path: 'decompression',
                    name: 'decompressionSettings',
                    builder: (context, state) =>
                        const DecompressionSettingsPage(),
                  ),
                  GoRoute(
                    path: 'planner-defaults',
                    name: 'plannerDefaultsSettings',
                    builder: (context, state) =>
                        const PlannerDefaultsSettingsPage(),
                  ),
                  GoRoute(
                    path: 'equipment-condition',
                    name: 'equipmentConditionSettings',
                    builder: (context, state) =>
                        const EquipmentConditionSettingsPage(),
                  ),
                ],
              ),
              GoRoute(
                path: 'visibility-scales',
                name: 'visibilityScales',
                builder: (context, state) => const VisibilityScalesPage(),
              ),
              GoRoute(
                path: 'equipment-default-view',
                name: 'equipmentDefaultView',
                builder: (context, state) => const EquipmentDefaultViewPage(),
              ),
              // The Default Visible Metrics page became the Default chart
              // preset (issue #5504); a saved link to it lands on the list.
              GoRoute(
                path: 'default-metrics',
                redirect: (context, state) => '/settings/chart-presets',
              ),
              GoRoute(
                path: 'chart-presets',
                name: 'chartPresets',
                builder: (context, state) => const ChartPresetsPage(),
                routes: [
                  // `default` is the Default preset.
                  GoRoute(
                    path: ':presetId',
                    name: 'chartPresetEditor',
                    builder: (context, state) => ChartPresetEditorPage(
                      presetId: state.pathParameters['presetId']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: 'metric-colors',
                name: 'metricColors',
                builder: (context, state) => const ProfileMetricColorsPage(),
              ),
              GoRoute(
                path: 'themes',
                name: 'themes',
                builder: (context, state) => const ThemeGalleryPage(),
              ),
              GoRoute(
                path: 'language',
                name: 'language',
                builder: (context, state) => const LanguageSettingsPage(),
              ),
              GoRoute(
                path: 'offline-maps',
                name: 'offlineMaps',
                builder: (context, state) => const OfflineMapsPage(),
              ),
              GoRoute(
                path: 'marine-life-identification',
                name: 'marineLifeIdentification',
                builder: (context, state) =>
                    const MarineLifeIdentificationPage(),
              ),
              GoRoute(
                path: 'wearable-import',
                name: 'wearableImport',
                onExit: confirmLeaveRunningImport,
                builder: (context, state) =>
                    const _HealthKitImportWizardRoute(),
              ),
              GoRoute(
                path: 'backup',
                name: 'backupSettings',
                builder: (context, state) => const BackupSettingsPage(),
              ),
              // A profile's hidden shared trips and sites (issue #2594).
              GoRoute(
                path: 'hidden-items',
                name: 'hiddenItems',
                builder: (context, state) => const HiddenItemsPage(),
              ),
              GoRoute(
                path: 'setup-assistant',
                name: 'setupAssistant',
                builder: (context, state) =>
                    const SetupWizardPage(mode: SetupWizardMode.settings),
              ),
              GoRoute(
                path: 'cloud-sync',
                name: 'cloudSync',
                builder: (context, state) => const CloudSyncPage(),
                routes: [
                  // The S3 and WebDAV settings pages became the account
                  // detail view (#3482); an old link or a restored window
                  // lands on Connected accounts instead of an error.
                  GoRoute(
                    path: 's3-config',
                    redirect: (_, _) => '/settings/connected-accounts',
                  ),
                  GoRoute(
                    path: 'webdav-config',
                    redirect: (_, _) => '/settings/connected-accounts',
                  ),
                  // Pairing for nearby Bluetooth sync (issue #3731).
                  GoRoute(
                    path: 'nearby-pair',
                    name: 'nearbyPair',
                    builder: (context, state) => const NearbyPairPage(),
                  ),
                ],
              ),
              // Shared site libraries (issue #2567).
              GoRoute(
                path: 'shared-libraries',
                name: 'sharedLibraries',
                builder: (context, state) => const SharedLibrariesPage(),
                routes: [
                  GoRoute(
                    path: 'connect',
                    name: 'sharedLibraryConnect',
                    builder: (context, state) => ConnectSharedLibraryPage(
                      initialPrefix: state.uri.queryParameters['prefix'],
                    ),
                  ),
                  GoRoute(
                    path: ':libraryId',
                    name: 'sharedLibrary',
                    builder: (context, state) => SharedLibraryPage(
                      libraryId: state.pathParameters['libraryId']!,
                    ),
                    routes: [
                      GoRoute(
                        path: 'members',
                        name: 'sharedLibraryMembers',
                        builder: (context, state) => SharedLibraryMembersPage(
                          libraryId: state.pathParameters['libraryId']!,
                        ),
                      ),
                      GoRoute(
                        path: 'suggestions',
                        name: 'sharedLibrarySuggestions',
                        builder: (context, state) => SuggestionInboxPage(
                          libraryId: state.pathParameters['libraryId']!,
                        ),
                      ),
                      GoRoute(
                        path: 'backups',
                        name: 'sharedLibraryBackups',
                        builder: (context, state) => LibraryBackupsPage(
                          libraryId: state.pathParameters['libraryId']!,
                        ),
                      ),
                      GoRoute(
                        path: 'connection',
                        name: 'sharedLibraryConnection',
                        builder: (context, state) =>
                            ChangeLibraryConnectionPage(
                              libraryId: state.pathParameters['libraryId']!,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
              // Media Storage merged into Photos & videos (issue #3482); old
              // links and pending setup items land on the new page.
              GoRoute(
                path: 'media-storage',
                name: 'mediaStorage',
                redirect: (context, state) =>
                    state.uri.path.endsWith('/transfers')
                    ? '/settings/photos-media/uploads'
                    : '/settings/photos-media',
                routes: [
                  GoRoute(
                    path: 'transfers',
                    name: 'mediaStorageTransfers',
                    redirect: (context, state) =>
                        '/settings/photos-media/uploads',
                  ),
                ],
              ),
              // Lightroom settings page hidden pending Adobe review
              // (lightroomUiEnabled). The route stays defined so any lingering
              // navigation to it (a deep link, or PendingSetupService which
              // computes '/settings/lightroom' for an on-device Lightroom
              // account) degrades gracefully by redirecting to the media
              // sources page instead of hitting an unknown-route error screen.
              GoRoute(
                path: 'lightroom',
                name: 'lightroom',
                redirect: (context, state) =>
                    lightroomUiEnabled ? null : '/settings/media-sources',
                builder: (context, state) => const LightroomSettingsPage(),
              ),
              GoRoute(
                path: 'immich',
                name: 'immich',
                builder: (context, state) => const ImmichSettingsPage(),
              ),
              GoRoute(
                path: 'photos-media',
                name: 'photosMedia',
                builder: (context, state) => const PhotosVideosPage(),
                routes: [
                  GoRoute(
                    path: 'uploads',
                    name: 'photosUploads',
                    builder: (context, state) => const TransfersPage(),
                  ),
                  GoRoute(
                    path: 'offline',
                    name: 'photosOffline',
                    builder: (context, state) => const OfflineCopiesPage(),
                  ),
                ],
              ),
              GoRoute(
                path: 'connected-accounts',
                name: 'connectedAccounts',
                builder: (context, state) => const ConnectedAccountsPage(),
                routes: [
                  GoRoute(
                    path: ':accountId',
                    name: 'connectedAccount',
                    builder: (context, state) => AccountDetailPage(
                      accountId: state.pathParameters['accountId']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: 'fix-dive-times',
                name: 'fixDiveTimes',
                builder: (context, state) => const FixDiveTimesPage(),
              ),
              GoRoute(
                path: 'reparse-dives',
                name: 'reparseDives',
                builder: (context, state) => const ReparseDivesPage(),
              ),
              GoRoute(
                path: 'raw-dive-data',
                name: 'rawDiveData',
                builder: (context, state) => const RawDiveDataPage(),
              ),
              GoRoute(
                path: 'repair-database',
                name: 'repairDatabase',
                // Over the navigation too: a running repair is not to be
                // left (issue #6053).
                parentNavigatorKey: rootNavigatorKey,
                builder: (context, state) => const RepairDatabasePage(),
              ),
              GoRoute(
                path: 'link-buddy-names',
                name: 'linkBuddyNames',
                builder: (context, state) => const LinkBuddyNamesPage(),
              ),
              GoRoute(
                path: 'retype-other-gear',
                name: 'retypeOtherGear',
                builder: (context, state) => const RetypeOtherGearPage(),
              ),
              GoRoute(
                path: 'debug-logs',
                name: 'debugLogs',
                builder: (context, state) => const DebugLogViewerPage(),
              ),
              GoRoute(
                path: 'trimix-mixer',
                name: 'trimixMixerSettings',
                builder: (context, state) => BlenderSettingsPage(
                  toolId: state.uri.queryParameters[kBlenderSettingsToolParam],
                ),
              ),
              GoRoute(
                path: 'media-sources',
                name: 'mediaSources',
                builder: (context, state) => const MediaSourcesPage(),
                routes: [
                  GoRoute(
                    path: 'network-sources',
                    name: 'networkSources',
                    builder: (context, state) => const NetworkSourcesPage(),
                  ),
                  GoRoute(
                    path: 'synology',
                    name: 'synologyAlbums',
                    builder: (context, state) => const SynologyAlbumsPage(),
                  ),
                ],
              ),
              GoRoute(
                path: 'diver-profile',
                name: 'diverProfile',
                builder: (context, state) => const DiverProfileHubPage(),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'newDiverProfile',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => const NewDiverPage(),
                  ),
                  GoRoute(
                    path: 'personal',
                    name: 'editPersonalInfo',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => const PersonalInfoEditPage(),
                  ),
                  GoRoute(
                    path: 'emergency',
                    name: 'editEmergencyContacts',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) =>
                        const EmergencyContactsEditPage(),
                  ),
                  GoRoute(
                    path: 'emergency-card',
                    name: 'emergencyCard',
                    builder: (context, state) => const EmergencyCardPage(),
                    routes: [
                      GoRoute(
                        path: 'add-chamber',
                        name: 'addChamber',
                        onExit: confirmLeaveRecordSitting,
                        builder: (context, state) => const AddChamberPage(),
                      ),
                      GoRoute(
                        path: 'chambers',
                        name: 'chambersDirectory',
                        builder: (context, state) =>
                            const ChambersDirectoryPage(),
                      ),
                      GoRoute(
                        path: 'tag',
                        name: 'emergencyTag',
                        builder: (context, state) => const EmergencyTagPage(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'medical',
                    name: 'editMedicalInfo',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => const MedicalInfoEditPage(),
                  ),
                  GoRoute(
                    // Insurance is a document now (issue #2613); old links
                    // land on the insurance documents.
                    path: 'insurance',
                    name: 'editInsurance',
                    redirect: (context, state) => '/documents?type=insurance',
                  ),
                  GoRoute(
                    path: 'notes',
                    name: 'editNotes',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) => const NotesEditPage(),
                  ),
                  GoRoute(
                    path: 'prior',
                    name: 'editPriorExperience',
                    onExit: confirmLeaveRecordSitting,
                    builder: (context, state) =>
                        const PriorExperienceEditPage(),
                  ),
                  GoRoute(
                    path: 'body-weight',
                    name: 'editBodyWeight',
                    builder: (context, state) => const BodyWeightEditPage(),
                  ),
                ],
              ),
            ],
          ),

          // Dive Types Management
          GoRoute(
            path: '/dive-types',
            name: 'diveTypes',
            builder: (context, state) => const DiveTypesPage(),
          ),
          // Certification currency rules (issue #2267)
          GoRoute(
            path: '/currency-rules',
            name: 'currencyRules',
            builder: (context, state) => const ManageCurrencyRulesPage(),
          ),
          // Site Types Management (issue #1765)
          GoRoute(
            path: '/site-types',
            name: 'siteTypes',
            builder: (context, state) => const SiteTypesPage(),
          ),

          // Dive Roles Management
          GoRoute(
            path: '/dive-roles',
            name: 'diveRoles',
            builder: (context, state) => const DiveRolesPage(),
          ),

          // Certification agencies and their certifications (issue #690).
          // :id is a built-in enum name or a custom agency id.
          GoRoute(
            path: '/certification-agencies',
            name: 'certificationAgencies',
            builder: (context, state) => const CertificationAgenciesPage(),
            routes: [
              GoRoute(
                path: ':id',
                name: 'certificationAgencyEdit',
                builder: (context, state) => CertificationAgencyEditPage(
                  agencyId: state.pathParameters['id']!,
                ),
              ),
            ],
          ),

          // Saved queries management (#2365)
          GoRoute(
            path: '/saved-queries',
            name: 'savedQueries',
            builder: (context, state) => const SavedQueriesPage(),
          ),

          // Logbook rules (#3513)
          GoRoute(
            path: '/rules',
            name: 'rules',
            builder: (context, state) => const RulesPage(),
          ),
          GoRoute(
            path: '/rules/new',
            name: 'ruleNew',
            onExit: confirmLeaveRecordSitting,
            builder: (context, state) => const RuleEditPage(),
          ),
          GoRoute(
            path: '/rules/history',
            name: 'ruleHistory',
            builder: (context, state) {
              // ?runs= lists just those runs (one import's, any profile).
              final runs = state.uri.queryParameters['runs'];
              return RuleHistoryPage(
                runIds: runs == null || runs.isEmpty ? null : runs.split(','),
              );
            },
          ),
          GoRoute(
            path: '/rules/history/:runId',
            name: 'ruleRun',
            builder: (context, state) =>
                RuleRunPage(runId: state.pathParameters['runId']!),
          ),
          GoRoute(
            path: '/rules/:id',
            name: 'ruleEdit',
            onExit: confirmLeaveRecordSitting,
            builder: (context, state) =>
                RuleEditPage(ruleId: state.pathParameters['id']),
          ),

          // Transmitter registry (issue #1365)
          GoRoute(
            path: '/transmitters',
            name: 'transmitters',
            builder: (context, state) => const TransmittersPage(),
            routes: [
              // A transmitter is an Equipment item (issue #3676): adding one
              // opens the item behind the serial, or starts one carrying it,
              // and an old edit link forwards to the item.
              GoRoute(
                path: 'new',
                name: 'newTransmitter',
                builder: (context, state) => TransmitterSetupRedirect(
                  serial: state.uri.queryParameters['serial'],
                  diveId: state.uri.queryParameters['dive'],
                ),
              ),
              GoRoute(
                path: ':transmitterId/edit',
                name: 'editTransmitter',
                builder: (context, state) => TransmitterItemRedirect(
                  transmitterId: state.pathParameters['transmitterId']!,
                ),
              ),
            ],
          ),

          // Tank Presets Management
          GoRoute(
            path: '/tank-presets',
            name: 'tankPresets',
            builder: (context, state) => const TankPresetsPage(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newTankPreset',
                onExit: confirmLeaveRecordSitting,
                // `?from=<id>`: a copy of that preset (issue #800).
                builder: (context, state) => TankPresetEditPage(
                  duplicateFromId: state.uri.queryParameters['from'],
                ),
              ),
              GoRoute(
                path: ':presetId/edit',
                name: 'editTankPreset',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => TankPresetEditPage(
                  presetId: state.pathParameters['presetId'],
                ),
              ),
            ],
          ),

          // Weight Presets Management (issue #1609, #1663)
          GoRoute(
            path: '/weight-presets',
            name: 'weightPresets',
            builder: (context, state) => const WeightPresetsPage(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newWeightPreset',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => const WeightPresetEditorPage(),
              ),
              GoRoute(
                path: ':presetId/edit',
                name: 'editWeightPreset',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => WeightPresetEditorPage(
                  presetId: state.pathParameters['presetId'],
                ),
              ),
            ],
          ),

          // Checklist Templates Management
          GoRoute(
            path: '/checklist-templates',
            name: 'checklistTemplates',
            builder: (context, state) => const ChecklistTemplatesPage(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newChecklistTemplate',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => const ChecklistTemplateEditPage(),
              ),
              GoRoute(
                path: ':templateId/edit',
                name: 'editChecklistTemplate',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => ChecklistTemplateEditPage(
                  templateId: state.pathParameters['templateId'],
                ),
              ),
            ],
          ),

          // Pre-dive checklists
          GoRoute(
            path: '/pre-dive-checklists',
            name: 'preDiveTemplates',
            builder: (context, state) => const PreDiveTemplatesPage(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'newPreDiveTemplate',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => const PreDiveTemplateEditPage(),
              ),
              GoRoute(
                path: ':templateId/edit',
                name: 'editPreDiveTemplate',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => PreDiveTemplateEditPage(
                  templateId: state.pathParameters['templateId'],
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/pre-dive-sessions',
            name: 'preDiveSessions',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const PreDiveSessionsPage(),
            ),
            routes: [
              GoRoute(
                path: ':sessionId',
                name: 'preDiveSessionRunner',
                builder: (context, state) => PreDiveSessionRunnerPage(
                  sessionId: state.pathParameters['sessionId']!,
                ),
              ),
            ],
          ),

          // Global search (#3882): a nav destination, inside the shell, so
          // the rail and bottom bar stay up beside it.
          GoRoute(
            path: kGlobalSearchLocation,
            name: 'globalSearch',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const GlobalSearchPage(),
            ),
          ),

          // Species: the seen-species page, with the catalog manager, the
          // species map, the editor and the detail page nested under it.
          // `manage`, `map` and `new` are declared before `:speciesId` so the
          // static segments win.
          GoRoute(
            path: '/species',
            name: 'species',
            // A nav destination: the rail and bottom bar reach it with `go`,
            // so it cross-fades like its siblings instead of animating in.
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const SpeciesPage(),
            ),
            routes: [
              GoRoute(
                path: 'manage',
                name: 'speciesManage',
                builder: (context, state) => const SpeciesManagePage(),
              ),
              GoRoute(
                path: 'map',
                name: 'speciesMap',
                builder: (context, state) => SpeciesMapPage(
                  initialSpeciesId: state.uri.queryParameters['species'],
                ),
              ),
              GoRoute(
                path: 'new',
                name: 'newSpecies',
                onExit: confirmLeaveRecordSitting,
                // The species page opened on a new species (issue #4527, plan
                // 11).
                builder: (context, state) => newSpeciesPage(),
              ),
              // ID practice (issue #5027). Before `:speciesId`, which would
              // take it for an id.
              GoRoute(
                path: 'practice',
                name: 'speciesPractice',
                builder: (context, state) => const SpeciesPracticePage(),
              ),
              // Covers from a folder of pictures (issue #5694), the folder in
              // `extra`. Only a computer has folders to choose from. Before
              // `:speciesId`, which would take it for an id.
              GoRoute(
                path: 'covers-from-folder',
                name: 'speciesCoversFromFolder',
                redirect: (context, state) =>
                    hasDesktopWindow() ? null : '/species',
                builder: (context, state) =>
                    SpeciesCoverFolderPage(folder: state.extra as String?),
              ),
              // Species to review (issue #4727): one dive with `?dive=`,
              // else the whole log. Before `:speciesId`, which would take
              // it for an id.
              GoRoute(
                path: 'review',
                name: 'speciesReview',
                builder: (context, state) {
                  final dive = state.uri.queryParameters['dive'];
                  return SpeciesReviewPage(
                    scope: dive == null
                        ? const LogReviewScope()
                        : DiveReviewScope(dive),
                  );
                },
              ),
              GoRoute(
                path: ':speciesId',
                name: 'speciesDetail',
                onExit: confirmLeaveRecordSitting,
                builder: (context, state) => SpeciesDetailPage(
                  speciesId: state.pathParameters['speciesId']!,
                  openUnlocked: state.uri.queryParameters['mode'] == 'edit',
                ),
              ),
              GoRoute(
                path: ':speciesId/edit',
                name: 'editSpecies',
                // The old address opens the page unlocked (issue #4527).
                redirect: speciesEditRedirect,
              ),
            ],
          ),

          // Tag Management
          GoRoute(
            path: '/tags',
            name: 'tagManage',
            builder: (context, state) => const TagManagePage(),
          ),

          // Dive Computers
          GoRoute(
            path: '/dive-computers',
            name: 'diveComputers',
            builder: (context, state) => const DeviceListPage(),
            routes: [
              GoRoute(
                path: 'discover',
                name: 'discoverDevice',
                onExit: confirmLeaveRunningImport,
                // ?equipment= binds the device it finds to that hand-added
                // Dive Computer item (issue #3676).
                builder: (context, state) => _DiveComputerDiscoveryWizardRoute(
                  bindEquipmentId: state.uri.queryParameters['equipment'],
                ),
              ),
              GoRoute(
                path: ':computerId',
                name: 'computerDetail',
                // A dive computer's page is its Equipment item's (issue
                // #3676); this forwards there, and its download child stays.
                builder: (context, state) => DiveComputerItemRedirect(
                  computerId: state.pathParameters['computerId']!,
                ),
                routes: [
                  GoRoute(
                    path: 'download',
                    name: 'computerDownload',
                    onExit: confirmLeaveRunningImport,
                    builder: (context, state) =>
                        _DiveComputerDownloadWizardRoute(
                          computerId: state.pathParameters['computerId']!,
                          forceFullDownload: parseForceFullQueryParam(
                            state.uri.queryParameters['forceFull'],
                          ),
                          connectionId: state.uri.queryParameters['connection'],
                        ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// Wrapper that creates a [HealthKitAdapter] with dependencies from Riverpod.
///
/// Falls back to a platform-unavailable screen when HealthKit is unavailable on
/// the current platform (i.e. [healthImportServiceProvider] returns null).
class _HealthKitImportWizardRoute extends ConsumerWidget {
  const _HealthKitImportWizardRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final healthService = ref.watch(healthImportServiceProvider);

    if (healthService == null) {
      // Not on an Apple platform — show a platform-unavailable screen.
      return const _HealthKitUnavailableScreen();
    }

    final diverId = ref.watch(currentDiverIdProvider) ?? '';
    final converter = ref.watch(importedDiveConverterProvider);
    final diveRepo = ref.watch(diveRepositoryProvider);

    final settings = ref.watch(unitFormatterProvider).settings;

    return UnifiedImportWizard(
      adapter: HealthKitAdapter(
        healthService: healthService,
        diveMatcher: const DiveMatcher(),
        converter: converter,
        diveRepository: diveRepo,
        diverId: diverId,
        ref: ref,
        settings: settings,
        tripForImports: ref.watch(importTripResolverProvider),
      ),
    );
  }
}

/// Shown when the HealthKit import route is opened on a non-Apple platform.
class _HealthKitUnavailableScreen extends StatelessWidget {
  const _HealthKitUnavailableScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.diveImport_healthkit_watchTitle),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: context.l10n.diveImport_healthkit_closeTooltip,
          onPressed: () => context.pop(),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.watch_off,
                  size: 64,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n.diveImport_healthkit_notAvailable,
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.diveImport_healthkit_notAvailableDescription,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wrapper that creates a [DiveComputerAdapter] for device discovery.
class _DiveComputerDiscoveryWizardRoute extends ConsumerWidget {
  const _DiveComputerDiscoveryWizardRoute({this.bindEquipmentId});

  final String? bindEquipmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diverId = ref.watch(currentDiverIdProvider) ?? '';
    final importService = ref.watch(diveImportServiceProvider);
    final computerRepo = ref.watch(diveComputerRepositoryProvider);
    final diveRepo = ref.watch(diveRepositoryProvider);
    final consolidationService = ref.watch(diveConsolidationServiceProvider);

    return UnifiedImportWizard(
      adapter: DiveComputerAdapter(
        importService: importService,
        computerRepository: computerRepo,
        diveRepository: diveRepo,
        consolidationService: consolidationService,
        diverId: diverId,
        ref: ref,
        bindEquipmentId: bindEquipmentId,
      ),
    );
  }
}

/// Wrapper that creates a [DiveComputerAdapter] for quick download
/// from a known (previously paired) computer.
///
/// The adapter is created once per route instance and reused across
/// rebuilds. [diveComputerByIdProvider] re-emits on every dive_computers
/// table tick, and a completed download writes that table (device serial
/// and firmware), so this widget rebuilds in the middle of the wizard. A
/// fresh adapter built here on every rebuild would carry none of the
/// downloaded dives, and the wizard's Review step would list nothing.
class _DiveComputerDownloadWizardRoute extends ConsumerStatefulWidget {
  const _DiveComputerDownloadWizardRoute({
    required this.computerId,
    this.forceFullDownload = false,
    this.connectionId,
  });

  final String computerId;
  final bool forceFullDownload;

  /// The connection to download over (issue #3106), from the detail page's
  /// Connections card; null downloads over this device's last-used one.
  final String? connectionId;

  @override
  ConsumerState<_DiveComputerDownloadWizardRoute> createState() =>
      _DiveComputerDownloadWizardRouteState();
}

class _DiveComputerDownloadWizardRouteState
    extends ConsumerState<_DiveComputerDownloadWizardRoute> {
  DiveComputerAdapter? _adapter;

  @override
  void didUpdateWidget(_DiveComputerDownloadWizardRoute oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.computerId != widget.computerId ||
        oldWidget.forceFullDownload != widget.forceFullDownload ||
        oldWidget.connectionId != widget.connectionId) {
      _adapter = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final computerAsync = ref.watch(
      diveComputerByIdProvider(widget.computerId),
    );
    final connectionsAsync = ref.watch(
      diveComputerConnectionsProvider(widget.computerId),
    );
    if (connectionsAsync.isLoading && !connectionsAsync.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // A failed connection read falls back to the legacy columns, as for a
    // computer with no connections yet.
    final connections =
        connectionsAsync.valueOrNull ?? const <DiveComputerConnection>[];

    return computerAsync.when(
      data: (computer) {
        if (computer == null) {
          return Scaffold(
            appBar: AppBar(
              title: Text(context.l10n.diveComputer_download_title),
            ),
            body: Center(
              child: Text(context.l10n.diveComputer_download_computerNotFound),
            ),
          );
        }
        final adapter = _adapter ??= DiveComputerAdapter(
          importService: ref.read(diveImportServiceProvider),
          computerRepository: ref.read(diveComputerRepositoryProvider),
          diveRepository: ref.read(diveRepositoryProvider),
          consolidationService: ref.read(diveConsolidationServiceProvider),
          diverId: ref.read(currentDiverIdProvider) ?? '',
          // This device's transport and address for it (issue #3106).
          knownComputer: computerForDownload(
            computer,
            connections,
            selected: connectionForDownload(
              connections,
              connectionId: widget.connectionId,
            ),
          ),
          ref: ref,
          forceFullDownload: widget.forceFullDownload,
        );
        // A new adapter is a new session: key the wizard on it so the reset
        // in didUpdateWidget starts the wizard over instead of handing a
        // fresh adapter to a wizard mid-flow (which pins the one it started
        // with).
        return UnifiedImportWizard(key: ObjectKey(adapter), adapter: adapter);
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.diveComputer_download_title)),
        body: Center(
          child: Text(
            context.l10n.diveComputer_download_errorWithMessage('$e'),
          ),
        ),
      ),
    );
  }
}

/// Wrapper that creates a [SuuntoCloudAdapter] with dependencies from
/// Riverpod, for importing dives from a Suunto cloud (app.suunto.com)
/// account.
class _SuuntoCloudImportWizardRoute extends ConsumerWidget {
  const _SuuntoCloudImportWizardRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diverId = ref.watch(currentDiverIdProvider) ?? '';
    final importService = ref.watch(diveImportServiceProvider);
    final computerRepo = ref.watch(diveComputerRepositoryProvider);
    final diveRepo = ref.watch(diveRepositoryProvider);
    final consolidationService = ref.watch(diveConsolidationServiceProvider);

    return UnifiedImportWizard(
      adapter: SuuntoCloudAdapter(
        importService: importService,
        computerRepository: computerRepo,
        diveRepository: diveRepo,
        consolidationService: consolidationService,
        diverId: diverId,
        routeWriter: SuuntoRouteWriter(
          repository: ref.watch(navTrackRepositoryProvider),
        ),
        buddyWriter: SuuntoBuddyWriter(
          repository: ref.watch(buddyRepositoryProvider),
        ),
        journalWriter: SuuntoJournalWriter(
          centers: ref.watch(diveCenterRepositoryProvider),
          dives: diveRepo,
          species: ref.watch(speciesRepositoryProvider),
        ),
        ref: ref,
      ),
    );
  }
}

/// Wrapper that creates a [SuuntoFileAdapter] with dependencies from
/// Riverpod, for importing Suunto app JSON exports (issue #1445), opened
/// with the files a hand-off, share or drop already chose.
class _SuuntoFileImportWizardRoute extends ConsumerWidget {
  const _SuuntoFileImportWizardRoute({required this.initialFiles});

  final List<SuuntoJsonFile> initialFiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diverId = ref.watch(currentDiverIdProvider) ?? '';
    final importService = ref.watch(diveImportServiceProvider);
    final computerRepo = ref.watch(diveComputerRepositoryProvider);
    final diveRepo = ref.watch(diveRepositoryProvider);
    final consolidationService = ref.watch(diveConsolidationServiceProvider);

    return UnifiedImportWizard(
      adapter: SuuntoFileAdapter(
        importService: importService,
        computerRepository: computerRepo,
        diveRepository: diveRepo,
        consolidationService: consolidationService,
        diverId: diverId,
        routeWriter: SuuntoRouteWriter(
          repository: ref.watch(navTrackRepositoryProvider),
        ),
        ref: ref,
        initialFiles: initialFiles,
      ),
    );
  }
}

/// Wrapper that creates a [GarminCloudAdapter] with dependencies from
/// Riverpod, for importing dives from a Garmin Connect account.
class _GarminCloudImportWizardRoute extends ConsumerWidget {
  const _GarminCloudImportWizardRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diverId = ref.watch(currentDiverIdProvider) ?? '';
    final importService = ref.watch(diveImportServiceProvider);
    final computerRepo = ref.watch(diveComputerRepositoryProvider);
    final diveRepo = ref.watch(diveRepositoryProvider);
    final consolidationService = ref.watch(diveConsolidationServiceProvider);

    return UnifiedImportWizard(
      adapter: GarminCloudAdapter(
        importService: importService,
        computerRepository: computerRepo,
        diveRepository: diveRepo,
        consolidationService: consolidationService,
        diverId: diverId,
        ref: ref,
      ),
    );
  }
}

/// Wrapper that creates a [DivelogsImportAdapter], for importing a logbook
/// from a divelogs.de account.
class _DivelogsImportWizardRoute extends ConsumerWidget {
  const _DivelogsImportWizardRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return UnifiedImportWizard(adapter: DivelogsImportAdapter(ref: ref));
  }
}

/// Parses the `forceFull` URL query parameter for the DC download route.
///
/// Strict equality against `'true'` — any other value (null, empty, `'1'`,
/// case variants, arbitrary strings) returns false. This conservative rule
/// keeps the URL contract unambiguous for shareability and logging.
bool parseForceFullQueryParam(String? value) => value == 'true';

/// The new-dive page for [state]: a prefill passed as `extra` (the OCR scan,
/// a passport tag), and the board's Log dive shortcut as the `tripId` and
/// `tripCylinderId` query parameters, on the dive page opened unlocked
/// ([newDiveRoutePage]).
Widget newDivePage(GoRouterState state) => newDiveRoutePage(
  prefill: state.extra as DivePrefill?,
  tripId: state.uri.queryParameters['tripId'],
  tripCylinderId: state.uri.queryParameters['tripCylinderId'],
);

/// `/dives/search` was Advanced Search and `/dives/explore` was Explore;
/// they are the Refine panel and Ask in the search row now (#2773), so an
/// old link or a bookmark lands on the dive list with its search row open.
/// The open flag is written after the frame: go_router evaluates a redirect
/// while parsing the location, which on a cold start happens while the
/// widget tree builds, where Riverpod refuses provider writes.
String redirectRetiredDiveSearch(BuildContext context, GoRouterState state) {
  final container = ProviderScope.containerOf(context, listen: false);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    container.read(diveSearchBarOpenProvider.notifier).state = true;
  });
  return '/dives';
}
