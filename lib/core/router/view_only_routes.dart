import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/shared/widgets/nav/nav_shortcuts.dart';

/// Where a view-only browser sends a link to a screen that changes the
/// logbook (issue #4165).
const String viewOnlyLocation = '/view-only';

/// Screens that change the logbook, or the store it is kept in: each route
/// and everything under it. The database refuses the change as well; this
/// says so before anything is typed.
const viewOnlySealedRoutes = <String>{
  // Dives
  '/dive-day',
  '/dives/new',
  '/dives/scan',
  '/dives/match-sites',
  '/dives/bulk-edit',
  '/dives/quality',
  '/dives/:diveId/edit',
  '/dives/:diveId/edit-profile',
  // Sites
  '/sites/new',
  '/sites/catalogue-review',
  '/sites/bulk-edit',
  '/sites/merge',
  '/sites/:siteId/edit',
  // Equipment
  '/equipment/new',
  '/equipment/sets/new',
  '/equipment/sets/:setId/edit',
  '/equipment/service-types',
  '/equipment/locations',
  '/equipment/cylinder-configs',
  '/equipment/catalogue-review',
  '/equipment/:equipmentId/edit',
  '/equipment/:equipmentId/transmitter',
  // People and paperwork
  '/buddies/new',
  '/buddies/merge',
  '/buddies/swap',
  '/buddies/card',
  '/buddies/groups',
  '/buddies/:buddyId/edit',
  '/certifications/new',
  '/certifications/:certificationId/edit',
  '/documents/new',
  '/documents/:documentId/edit',
  '/courses/new',
  '/courses/:courseId/edit',
  // An incident has only its editor.
  '/incidents/new',
  '/incidents/:incidentId',
  // Places and trips
  '/dive-centers/new',
  '/dive-centers/import',
  '/dive-centers/:centerId/edit',
  '/trips/new',
  '/trips/:tripId/edit',
  '/tracks/underwater/:id/align',
  '/nav-routes/:id/align',
  // Species
  '/species/new',
  '/species/manage',
  '/species/practice',
  '/species/covers-from-folder',
  '/species/review',
  '/species/:speciesId/edit',
  // Import. Transfer itself stays, for its export.
  '/transfer/import-wizard',
  '/transfer/import-cloud/suunto',
  '/transfer/import-file/suunto',
  '/transfer/import-cloud/garmin',
  '/transfer/import-cloud/divelogs',
  '/dive-computers',
  // The lists the logbook is built from
  '/dive-types',
  '/currency-rules',
  '/site-types',
  '/dive-roles',
  '/certification-agencies',
  '/saved-queries',
  '/rules',
  '/transmitters',
  '/tank-presets',
  '/weight-presets',
  '/checklist-templates',
  '/pre-dive-checklists',
  '/tags',
  // Settings that change the logbook, the store or this browser's accounts
  '/settings/change-log/settings',
  '/settings/storage',
  '/settings/storage-usage',
  '/settings/setup',
  '/settings/setup-assistant',
  '/settings/import-options',
  '/settings/data-tools',
  '/settings/agent-access',
  '/settings/table-editor',
  '/settings/offline-maps',
  '/settings/marine-life-identification',
  '/settings/wearable-import',
  '/settings/backup',
  '/settings/hidden-items',
  '/settings/cloud-sync/nearby-pair',
  '/settings/shared-libraries',
  '/settings/media-storage',
  '/settings/media-sources',
  '/settings/photos-media',
  '/settings/lightroom',
  '/settings/immich',
  '/settings/connected-accounts',
  '/settings/fix-dive-times',
  '/settings/reparse-dives',
  '/settings/raw-dive-data',
  '/settings/repair-database',
  '/settings/link-buddy-names',
  '/settings/retype-other-gear',
  '/settings/diver-profile/new',
  '/settings/diver-profile/personal',
  '/settings/diver-profile/emergency',
  '/settings/diver-profile/emergency-card/add-chamber',
  '/settings/diver-profile/emergency-card/tag',
  '/settings/diver-profile/medical',
  '/settings/diver-profile/notes',
  '/settings/diver-profile/prior',
  '/settings/diver-profile/body-weight',
};

/// Screens that show the logbook and are safe to open, each on its own: a
/// page added under one of them is not covered by it. A test holds the
/// router to these two tables, so a new route needs a decision.
///
/// A preference page is here because its choices are shown and locked, and
/// a planner because it works without saving.
const viewOnlyOpenRoutes = <String>{
  viewOnlyLocation,
  '/welcome',
  '/demo-unavailable',
  '/unavailable-in-browser',
  '/dashboard',
  '/shortcut/:id',
  '/search',
  '/records',
  '/media',
  '/reference',
  '/reference/:topicId',
  '/planning',
  '/planning/dive-planner',
  '/planning/dive-planner/compare',
  '/planning/dive-planner/chart',
  '/planning/dive-planner/:planId',
  '/planning/planned-dives',
  '/planning/deco-calculator',
  '/planning/gas-calculators',
  '/planning/gas-calculators/mod',
  '/planning/gas-calculators/best-mix',
  '/planning/gas-calculators/rmv',
  '/planning/gas-calculators/consumption',
  '/planning/gas-calculators/rock-bottom',
  '/planning/gas-calculators/mnd',
  '/planning/gas-calculators/icd',
  '/planning/gas-calculators/density',
  '/planning/gas-calculators/blender',
  '/planning/gas-calculators/blender/invoices',
  '/planning/gas-calculators/blender/invoices/:invoiceId',
  '/planning/gas-blender',
  '/planning/gas-blender/trimix',
  '/planning/gas-blender/trimix/invoices',
  '/planning/gas-blender/trimix/invoices/:invoiceId',
  '/planning/gas-blender/nitrox',
  '/planning/gas-blender/top-up',
  '/planning/gas-blender/transfill',
  '/planning/weight-calculator',
  '/planning/trim-calculator',
  '/planning/surface-interval',
  '/planning/no-fly',
  // The same page, as a tap on the iOS widget opens it (issue #5255).
  '/no-fly',
  '/planning/cns-otu',
  '/planning/unit-converter',
  '/planning/gps-logger',
  '/dives',
  '/dives/activity',
  '/dives/search',
  '/dives/compare-3d',
  '/dives/explore',
  '/dives/:diveId',
  '/sites',
  '/sites/map',
  '/sites/catalogue',
  '/sites/catalogue/:catalogueId',
  '/sites/import',
  '/sites/lakes',
  '/sites/lakes/:waterId',
  '/sites/:siteId',
  '/equipment',
  '/equipment/sets',
  '/equipment/sets/:setId',
  '/equipment/catalogue',
  '/equipment/catalogue/compare',
  '/equipment/catalogue/:recordId',
  '/equipment/tag',
  '/equipment/gear-tag',
  '/equipment/:equipmentId',
  '/equipment/:equipmentId/passport',
  '/equipment/:equipmentId/gear-passport',
  '/buddies',
  '/buddies/:buddyId',
  '/training',
  '/certifications',
  '/certifications/wallet',
  '/certifications/:certificationId',
  '/documents',
  '/documents/:documentId',
  '/courses',
  '/courses/:courseId',
  '/incidents',
  '/dive-centers',
  '/dive-centers/map',
  '/dive-centers/:centerId',
  '/trips',
  '/trips/:tripId',
  '/trips/:tripId/gallery',
  '/trips/:tripId/cylinders',
  '/tracks',
  '/tracks/map',
  '/tracks/gps/:id',
  '/tracks/underwater/:id',
  '/tracks/underwater/:id/3d',
  '/gps-log',
  '/gps-log/map',
  '/gps-log/:id',
  '/nav-routes',
  '/nav-routes/:id',
  '/nav-routes/:id/3d',
  '/pre-dive-sessions',
  '/pre-dive-sessions/:sessionId',
  '/species',
  '/species/map',
  '/species/:speciesId',
  '/insights',
  '/insights/overview',
  '/insights/gas',
  '/insights/progression',
  '/insights/conditions',
  '/insights/social',
  '/insights/geographic',
  '/insights/map',
  '/insights/marine-life',
  '/insights/time-patterns',
  '/insights/equipment',
  '/insights/profile',
  '/insights/observations',
  '/insights/focus',
  '/insights/connections',
  '/connections',
  '/transfer',
  '/settings',
  '/settings/section/:sectionId',
  '/settings/change-log',
  '/settings/change-log/:id',
  '/settings/data-quality',
  '/settings/appearance',
  '/settings/appearance/home',
  '/settings/appearance/home/key-numbers',
  '/settings/appearance/navigation',
  '/settings/appearance/column-config',
  '/settings/appearance/dives',
  '/settings/appearance/sites',
  '/settings/appearance/buddies',
  '/settings/appearance/trips',
  '/settings/appearance/equipment',
  '/settings/appearance/dive-centers',
  '/settings/appearance/certifications',
  '/settings/appearance/courses',
  '/settings/currencies',
  '/settings/dive-detail-sections',
  '/settings/site-detail-sections',
  '/settings/equipment-detail-sections',
  '/settings/equipment-detail-sections/types',
  '/settings/safety',
  '/settings/safety/review',
  '/settings/safety/decompression',
  '/settings/safety/planner-defaults',
  '/settings/safety/equipment-condition',
  '/settings/visibility-scales',
  '/settings/equipment-default-view',
  '/settings/default-metrics',
  // Chart presets (issue #5504): shown, with every row locked.
  '/settings/chart-presets',
  '/settings/chart-presets/:presetId',
  '/settings/metric-colors',
  '/settings/themes',
  '/settings/language',
  // Where a browser signs in and unlocks again, and is forgotten.
  '/settings/cloud-sync',
  '/settings/cloud-sync/s3-config',
  '/settings/cloud-sync/webdav-config',
  '/settings/debug-logs',
  // A report is kept on this device and sent to the relay (issue #5979); it
  // never reaches the logbook.
  '/report-problem',
  '/report-problem/preview',
  '/my-reports',
  '/settings/trimix-mixer',
  '/settings/diver-profile',
  '/settings/diver-profile/insurance',
  '/settings/diver-profile/emergency-card',
  '/settings/diver-profile/emergency-card/chambers',
};

/// The sections of an open page that change the logbook, by the page's route
/// and its `?selected=` value.
const _sealedSections = <String, Set<String>>{
  '/transfer': {'import', 'cloud', 'computers', 'navConsoles'},
};

/// The `?mode=` values that open a page unlocked or on a new record.
const _editModes = {'edit', 'new'};

/// Whether [location] opens a screen that changes the logbook. A location no
/// route serves is not sealed: the router says it is not found.
bool viewOnlySeals(String location) {
  final uri = Uri.tryParse(location);
  final shortcut = uri == null ? null : navShortcutForLocation(uri);
  // A canonical path is never an alias, so this recurses once at most.
  if (shortcut != null) return viewOnlySeals(shortcut.canonicalPath);
  final path = uri?.path ?? location;
  if (uri != null) {
    final query = _queryOf(uri);
    if (_editModes.contains(query['mode'])) return true;
    if (_sealedSections[path]?.contains(query['selected']) ?? false) {
      return true;
    }
  }
  final segments = _segmentsOf(path);
  final sealed = _closest(viewOnlySealedRoutes, segments, andBelow: true);
  if (sealed < 0) return false;
  return sealed > _closest(viewOnlyOpenRoutes, segments, andBelow: false);
}

/// The router redirect for a view-only browser: a screen that changes the
/// logbook goes to the page that says so. Nothing changes anywhere else.
String? viewOnlyRedirect(String location) =>
    ViewOnlyMode.instance.isActive && viewOnlySeals(location)
    ? viewOnlyLocation
    : null;

/// How many words of the best match in [routes] for [segments] are spelled
/// out rather than a `:param`, or -1 when none matches. The router picks the
/// same way between `/dives/new` and `/dives/:diveId`.
int _closest(
  Set<String> routes,
  List<String> segments, {
  required bool andBelow,
}) {
  var best = -1;
  for (final route in routes) {
    final parts = _segmentsOf(route);
    final fits = andBelow
        ? parts.length <= segments.length
        : parts.length == segments.length;
    if (!fits) continue;
    var words = 0;
    var matches = true;
    for (var i = 0; matches && i < parts.length; i++) {
      if (parts[i].startsWith(':')) continue;
      matches = parts[i] == segments[i];
      words++;
    }
    if (matches && words > best) best = words;
  }
  return best;
}

List<String> _segmentsOf(String path) =>
    path.split('/').where((s) => s.isNotEmpty).toList();

/// The query of [uri]; one Dart cannot decode (a truncated escape a link may
/// carry) counts as none, so the page opens as it would anywhere else.
Map<String, String> _queryOf(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return const {};
  }
}
