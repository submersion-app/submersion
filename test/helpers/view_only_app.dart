import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../features/lake_map/presentation/lake_map_fixtures.dart'
    show lakeCoverage;
import 'fake_hosts.dart';
import 'fake_path_provider.dart';
import 'global_test_defaults.dart';
import 'test_database.dart';
import 'view_only_database.dart';
import 'view_only_logbook.dart';

/// A transparent pixel, for every map tile.
const _tile =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==';

/// Where the map tiles look for their cache.
class _CacheFolder extends PathProviderPlatform {
  @override
  Future<String?> getApplicationCachePath() async => Directory.systemTemp.path;
}

/// The app of a view-only browser on a full logbook (issue #4165): the app's
/// own router, behind the real write lock.
class ViewOnlyApp {
  ViewOnlyApp._(this._tester, this._router, this._ids, this._refused);

  final WidgetTester _tester;
  final GoRouter _router;

  /// The seeded logbook's ids by route parameter.
  final Map<String, String> _ids;
  final List<String> _refused;

  /// Opens [page], a route path whose parameters name seeded records.
  Future<void> open(String page) async {
    _router.go(
      [
        for (final part in page.split('/'))
          part.startsWith(':') ? _ids[part.substring(1)]! : part,
      ].join('/'),
    );
    await settle();
    expect(find.byType(ErrorWidget), findsNothing, reason: page);
  }

  Future<void> settle({int rounds = 10}) async {
    for (var i = 0; i < rounds; i++) {
      await _tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await _tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The tables of the writes refused since the last call.
  List<String> takeRefused() {
    final taken = [..._refused];
    _refused.clear();
    return taken;
  }
}

/// Runs [body] on a [ViewOnlyApp] in a window of [size].
Future<void> withViewOnlyApp(
  WidgetTester tester,
  Size size,
  Future<void> Function(ViewOnlyApp app) body,
) async {
  serveFakeHost(
    'tile.openstreetmap.org',
    FakeResponse.bytes(base64Decode(_tile), contentType: 'image/png'),
  );
  // The weather a site page asks for, which it does without.
  serveFakeHost('archive-api.open-meteo.com');
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  useFakePathProvider(_CacheFolder());
  SharedPreferences.setMockInitialValues({currentDiverIdKey: viewOnlyDiverId});
  final prefs = await SharedPreferences.getInstance();
  final refused = <String>[];
  final refusals = ViewOnlyRefusals.instance.stream.listen(refused.add);
  addTearDown(refusals.cancel);
  late final Map<String, String> ids;
  await tester.runAsync(() async {
    await setUpViewOnlyTestDatabase();
    ids = await seedViewOnlyLogbook();
  });
  ViewOnlyMode.instance.debugActive = true;
  addTearDown(() async {
    applyGlobalTestDefaults();
    await tearDownTestDatabase();
  });

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      // As in a browser, which has no lake pack.
      lakeCoverage(null),
      logFileServiceProvider.overrideWithValue(
        LogFileService(logDirectory: Directory.systemTemp.path),
      ),
    ],
  );
  final router = container.read(appRouterProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  final app = ViewOnlyApp._(tester, router, ids, refused);
  await app.settle(rounds: 20);
  await body(app);

  // Left at once, so no page's timer outlives the test.
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(seconds: 10));
}
