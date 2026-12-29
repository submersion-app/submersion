import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/dive_day_location.dart';
import 'package:submersion/shared/widgets/nav/nav_shortcuts.dart';

/// Where a browser sends the user for a screen it cannot serve.
const String webUnavailableLocation = '/unavailable-in-browser';

/// Why a feature is missing in a browser, which is what the page explains.
enum WebUnavailableReason { hardware, background, files, icloud, git }

/// Features whose screens a browser cannot serve, each with its reason.
enum WebUnavailableFeature {
  diveComputers(WebUnavailableReason.hardware),
  paperScan(WebUnavailableReason.hardware),
  wearableImport(WebUnavailableReason.hardware),
  nearby(WebUnavailableReason.hardware),
  offlineMaps(WebUnavailableReason.files),
  agentAccess(WebUnavailableReason.background),
  marineLifeId(WebUnavailableReason.files),
  offlineCopies(WebUnavailableReason.files),

  /// Dive day records a GPS track with the page in the background and marks
  /// dives from the lock screen (issue #6052).
  diveDay(WebUnavailableReason.background);

  const WebUnavailableFeature(this.reason);

  final WebUnavailableReason reason;
}

/// Screens a browser cannot serve, by the route that opens them (a `:param`
/// segment matches any value). A location under one of these routes opens
/// the "not available in a browser" page instead, so a bookmark or a deep
/// link says why rather than failing on a missing plugin.
const webUnavailableRoutePrefixes = <String, WebUnavailableFeature>{
  '/dive-computers': WebUnavailableFeature.diveComputers,
  '/dives/scan': WebUnavailableFeature.paperScan,
  '/settings/wearable-import': WebUnavailableFeature.wearableImport,
  '/settings/cloud-sync/nearby-pair': WebUnavailableFeature.nearby,
  '/buddies/swap': WebUnavailableFeature.nearby,
  '/settings/offline-maps': WebUnavailableFeature.offlineMaps,
  '/settings/agent-access': WebUnavailableFeature.agentAccess,
  // Runs the native dive parser over stored raw data (issue #224).
  '/settings/reparse-dives': WebUnavailableFeature.diveComputers,
  // On-device models kept as files, run by a native engine (issue #4668).
  '/settings/marine-life-identification': WebUnavailableFeature.marineLifeId,
  // Copies of the store's media kept as files on the device (issue #5443).
  '/settings/photos-media/offline': WebUnavailableFeature.offlineCopies,
  // Records in the background and marks from the lock screen (issue #6052).
  kDiveDayLocation: WebUnavailableFeature.diveDay,
};

/// Sections a browser cannot serve on a page it can, by the page's route and
/// the `?selected=` value that opens each one. The page's own list leaves
/// them out; this covers a bookmark or a typed link to one.
const webUnavailableSections = <String, Map<String, WebUnavailableFeature>>{
  // The section's auto-connect starts a Bluetooth scan as it opens.
  // A navigation console is reached over Bluetooth as well (issue #5586).
  '/transfer': {
    'computers': WebUnavailableFeature.diveComputers,
    'navConsoles': WebUnavailableFeature.diveComputers,
  },
};

/// The feature [location] belongs to when a browser cannot serve it, or null.
///
/// A nav shortcut's alias location is treated as the page it opens
/// (#4210): a pinned Dive Computers section is still that section.
WebUnavailableFeature? webUnavailableFeatureFor(String location) {
  final uri = Uri.tryParse(location);
  final shortcut = uri == null ? null : navShortcutForLocation(uri);
  // A canonical path is never an alias, so this recurses once at most.
  if (shortcut != null) return webUnavailableFeatureFor(shortcut.canonicalPath);
  final path = uri?.path ?? location;
  final sections = webUnavailableSections[path];
  if (uri != null && sections != null) {
    final feature = sections[_selectedSection(uri)];
    if (feature != null) return feature;
  }
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  for (final MapEntry(key: route, value: feature)
      in webUnavailableRoutePrefixes.entries) {
    final parts = route.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length > segments.length) continue;
    var matches = true;
    for (var i = 0; i < parts.length; i++) {
      if (!parts[i].startsWith(':') && parts[i] != segments[i]) {
        matches = false;
        break;
      }
    }
    if (matches) return feature;
  }
  return null;
}

/// The `?selected=` value of [uri], or null. Only a page with sections
/// decodes its query here, and a query Dart cannot decode (a truncated
/// UTF-8 escape a link may carry) counts as no section, so the page opens
/// as it would anywhere else.
String? _selectedSection(Uri uri) {
  try {
    return uri.queryParameters['selected'];
  } on FormatException {
    return null;
  }
}

/// The router redirect for the browser: a location the browser cannot serve
/// goes to the unavailable page; anywhere else, and on a native build,
/// nothing changes.
String? webUnavailableRedirect(DeviceCapabilities caps, String location) {
  if (!caps.isBrowser) return null;
  final feature = webUnavailableFeatureFor(location);
  if (feature == null) return null;
  return '$webUnavailableLocation?feature=${feature.name}';
}

/// Whether [caps] can serve the page [shortcut] opens, so the Add shortcut
/// picker can leave out the ones a browser would only explain away (#4210).
bool navShortcutServable(DeviceCapabilities caps, NavShortcut shortcut) =>
    webUnavailableRedirect(caps, shortcut.canonicalPath) == null;
