import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/browser_origin_storage.dart';

/// Reloads this page and asks the site's other tabs to reload too, so a
/// database worker they share starts again (issue #5174). Browser only: a
/// native build has no page, and nothing offers this there.
void reloadEveryTab() {
  BrowserOriginStorage.announceDatabaseStopped();
  BrowserOriginStorage.reloadPage();
}

/// What a Reload page button runs; a test puts a recorder in its place.
final pageReloaderProvider = Provider<void Function()>((ref) => reloadEveryTab);

/// Asks the site's other tabs to reload, since what they read at their start
/// has changed; this one stays. Does nothing in a native build. A test puts
/// a recorder in its place.
final otherTabsReloaderProvider = Provider<void Function()>(
  (ref) => BrowserOriginStorage.announceLibraryChanged,
);
