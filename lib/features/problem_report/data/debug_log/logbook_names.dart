import 'dart:convert';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';

/// Where the logbook holds what a diver or a synced device can name, by table
/// and column. Rows the app ships, marked by `is_built_in`, do not count. An
/// `id` is listed where the app makes it from the name.
///
/// A test finds every column that sounds like a name and is missing both here
/// and in [unmaskedNameColumns].
const maskedNameColumns = <String, Map<String, NameKind>>{
  'divers': {
    'name': NameKind.person,
    'email': NameKind.person,
    'phone': NameKind.person,
    'social_handle': NameKind.person,
    'emergency_contact_name': NameKind.person,
    'emergency_contact_phone': NameKind.person,
    'emergency_contact2_name': NameKind.person,
    'emergency_contact2_phone': NameKind.person,
    'insurance_policy_number': NameKind.person,
    'insurance_emergency_phone': NameKind.person,
    'insurance_phone': NameKind.person,
  },
  'buddies': {
    'name': NameKind.person,
    'name_suffix': NameKind.person,
    'email': NameKind.person,
    'phone': NameKind.person,
    'social_handle': NameKind.person,
    'country': NameKind.place,
  },
  'buddy_groups': {'name': NameKind.person},
  'dive_sites': {
    'name': NameKind.site,
    'mooring_number': NameKind.site,
    'city': NameKind.place,
    'country': NameKind.place,
    'region': NameKind.place,
    'island': NameKind.place,
    'body_of_water': NameKind.place,
    'address': NameKind.place,
    'phone': NameKind.site,
    'email': NameKind.site,
  },
  'site_features': {'name': NameKind.site},
  'site_types': {'id': NameKind.item, 'name': NameKind.item},
  'shared_site_suggestions': {'member_name': NameKind.person},
  'trips': {
    'name': NameKind.trip,
    'location': NameKind.place,
    'resort_name': NameKind.trip,
    'liveaboard_name': NameKind.trip,
  },
  'liveaboard_detail_records': {
    'vessel_name': NameKind.trip,
    'operator_name': NameKind.trip,
    'embark_port': NameKind.place,
    'disembark_port': NameKind.place,
  },
  'trip_itinerary_days': {'port_name': NameKind.place},
  'trip_checklists': {'name': NameKind.item},
  'dives': {
    'name': NameKind.item,
    'buddy': NameKind.person,
    'dive_master': NameKind.person,
    'boat_name': NameKind.trip,
    'boat_captain': NameKind.person,
    'dive_operator': NameKind.center,
    'dive_computer_serial': NameKind.computer,
  },
  'dive_data_sources': {'computer_serial': NameKind.computer},
  'dive_centers': {
    'name': NameKind.center,
    'city': NameKind.place,
    'country': NameKind.place,
    'state_province': NameKind.place,
    'street': NameKind.place,
    'phone': NameKind.center,
    'whatsapp': NameKind.center,
    'email': NameKind.center,
    'affiliation_numbers': NameKind.center,
  },
  'cylinder_fills': {'station_name': NameKind.center},
  'equipment': {'name': NameKind.gear, 'serial_number': NameKind.gear},
  'equipment_sets': {'name': NameKind.gear},
  'equipment_set_geofences': {'label': NameKind.place},
  'equipment_locations': {'name': NameKind.place},
  'transmitters': {'transmitter_serial': NameKind.gear, 'label': NameKind.gear},
  'dive_tanks': {'transmitter_serial': NameKind.gear},
  'dive_computers': {
    'name': NameKind.computer,
    'serial_number': NameKind.computer,
    'bluetooth_address': NameKind.computer,
  },
  'dive_computer_connections': {'address': NameKind.computer},
  'courses': {
    'name': NameKind.course,
    'location': NameKind.place,
    'instructor_name': NameKind.person,
    'instructor_number': NameKind.person,
  },
  'course_instructors': {'name': NameKind.person, 'number': NameKind.person},
  'course_requirements': {'name': NameKind.course},
  'certifications': {
    'name': NameKind.certification,
    'card_number': NameKind.certification,
    'credential_card_numbers': NameKind.certification,
    'instructor_name': NameKind.person,
    'instructor_number': NameKind.person,
  },
  'certification_currency_rules': {'name': NameKind.certification},
  'custom_certification_agencies': {'name': NameKind.certification},
  'custom_certification_levels': {'name': NameKind.certification},
  'dive_plans': {'name': NameKind.plan, 'dive_name': NameKind.plan},
  'dive_plan_series': {'name': NameKind.plan},
  'dive_plan_mission_legs': {'label': NameKind.plan},
  'dive_plan_mission_members': {
    'display_name': NameKind.person,
    'scooter_name': NameKind.gear,
  },
  'dive_scenarios': {'name': NameKind.plan},
  'documents': {
    'title': NameKind.item,
    'reference_number': NameKind.item,
    'emergency_phone': NameKind.item,
    'phone': NameKind.item,
  },
  'media': {'signer_name': NameKind.person},
  'media_smart_albums': {'name': NameKind.item},
  'media_subscriptions': {'display_name': NameKind.account},
  'network_credential_hosts': {
    'hostname': NameKind.account,
    'display_name': NameKind.account,
  },
  'connected_accounts': {
    'label': NameKind.account,
    'nickname': NameKind.account,
    'account_identifier': NameKind.account,
  },
  'nearby_peers': {'display_name': NameKind.device},
  'gps_tracks': {'name': NameKind.item, 'device_name': NameKind.device},
  'nav_tracks': {'name': NameKind.item, 'device_name': NameKind.device},
  'rule_runs': {'source_label': NameKind.item, 'device_label': NameKind.device},
  'shared_libraries': {'name': NameKind.account},
  'shared_library_members': {'display_name': NameKind.person},
  'shared_library_memberships': {
    'display_name': NameKind.person,
    'library_name': NameKind.account,
  },
  'emergency_chambers': {
    'name': NameKind.item,
    'city': NameKind.place,
    'country': NameKind.place,
    'phone': NameKind.item,
  },
  'cached_regions': {'name': NameKind.place},
  'species': {'common_name': NameKind.item},
  'tags': {'name': NameKind.item},
  'dive_types': {
    'id': NameKind.item,
    'name': NameKind.item,
    'short_name': NameKind.item,
  },
  'dive_roles': {'name': NameKind.item},
  'service_kinds': {'name': NameKind.item},
  'saved_queries': {'name': NameKind.item},
  'rules': {'name': NameKind.item},
  'connection_maps': {'name': NameKind.item},
  'chart_presets': {'name': NameKind.item},
  'csv_presets': {'name': NameKind.item},
  'field_presets': {'name': NameKind.item},
  'cylinder_configs': {'name': NameKind.item},
  'tank_presets': {
    'id': NameKind.item,
    'name': NameKind.item,
    'display_name': NameKind.item,
  },
  'weight_presets': {'display_name': NameKind.item},
  'checklist_templates': {'name': NameKind.item},
  'pre_dive_checklist_templates': {'name': NameKind.item},
};

/// Columns that sound like names and are left alone, because nobody is named
/// in them or another rule covers them.
const unmaskedNameColumns = <String, Set<String>>{
  // Data that comes with the app or from a public service.
  'noaa_tide_stations': {'name'},
  'site_catalogue': {'name', 'country', 'region'},
  'species': {'scientific_name'},
  // Agencies by a fixed key, and settings.
  'certifications': {'agency'},
  'courses': {'agency'},
  'diver_settings': {'emergency_region'},
  // The kind of watch, such as "Apple Watch".
  'dive_energy_records': {'source_name'},
  // The kind and place of a cylinder or weight, such as "Back gas" or
  // "AL80", and copies of preset names.
  'cylinder_config_items': {'label'},
  'dive_plan_tanks': {'name', 'preset_name'},
  'dive_tanks': {'tank_name', 'preset_name'},
  'dive_weights': {'label'},
  'transmitters': {'preset_name'},
  'trip_cylinders': {'label', 'preset_name'},
  'trip_cylinder_events': {'bottle_label'},
  'weight_preset_entries': {'label'},
  'dive_center_gear_notes': {'label'},
  'dive_center_prices': {'label'},
  // Items of checklists, which are never logged, and copies of their names.
  'checklist_template_sections': {'title'},
  'checklist_template_items': {'title'},
  'trip_checklist_sections': {'title'},
  'trip_checklist_items': {'title'},
  'pre_dive_checklist_template_sections': {'title'},
  'pre_dive_checklist_template_items': {'title', 'value_label'},
  'pre_dive_sessions': {'template_name', 'equipment_set_name'},
  'pre_dive_session_sections': {'title'},
  'pre_dive_session_items': {'title', 'value_label'},
  // File names, which have a rule of their own.
  'document_pages': {'file_name'},
  'dive_data_sources': {'source_file_name'},
  'imported_files': {'file_name'},
  'media': {'original_filename'},
  // Copies of what other tables name.
  'change_log_operations': {'label', 'root_label'},
  'change_log_fields': {'column_name'},
  'change_log_events': {'table_name'},
  'rule_run_changes': {'rule_name'},
};

/// Columns that hold several names, or several numbers as JSON.
const _lists = {'buddy', 'affiliation_numbers', 'credential_card_numbers'};

/// What else identifies a product, by table: its maker's column, then its
/// model's.
const _products = {
  'equipment': ('brand', 'model'),
  'dive_computers': ('manufacturer', 'model'),
};

/// Everything named in the logbook, for all divers on this device.
Future<List<KnownName>> loadLogbookNames(AppDatabase db) async {
  final builtIn = {
    for (final table in db.allTables)
      if (table.$columns.any((column) => column.$name == 'is_built_in'))
        table.actualTableName,
  };
  final names = <KnownName>[];
  for (final MapEntry(key: table, value: columns)
      in maskedNameColumns.entries) {
    for (final MapEntry(key: column, value: kind) in columns.entries) {
      final product = column == 'name' ? _products[table] : null;
      final rows = await db.customSelect('''
SELECT DISTINCT "$column" AS name
  ${product == null ? '' : ', "${product.$1}" AS maker, "${product.$2}" AS model'}
FROM "$table"
WHERE "$column" IS NOT NULL AND "$column" <> ''
  ${builtIn.contains(table) ? 'AND is_built_in = 0' : ''}
''').get();
      for (final row in rows) {
        final name = row.read<String>('name');
        // The model is often what a maintainer needs most.
        if (product != null &&
            _isProduct(
              name,
              row.readNullable<String>('maker') ?? '',
              row.readNullable<String>('model') ?? '',
            )) {
          continue;
        }
        final parts = _lists.contains(column) ? _namesIn(name) : [name];
        names.addAll([for (final part in parts) (kind: kind, text: part)]);
      }
    }
  }
  return names;
}

bool _isProduct(String name, String maker, String model) => {
  normalize(maker),
  normalize(model),
  normalize('$maker $model'),
}.contains(normalize(name));

List<String> _namesIn(String text) {
  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      return _leaves(jsonDecode(text)).toList();
    } on FormatException {
      // Then it is text that happens to start like JSON.
    }
  }
  return text.split(RegExp(r'\s*[,;/&\n]\s*'));
}

Iterable<String> _leaves(Object? json) => switch (json) {
  final Map<String, dynamic> map => map.values.expand(_leaves),
  final List<dynamic> list => list.expand(_leaves),
  null => const [],
  _ => ['$json'],
};
