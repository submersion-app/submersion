import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/helpers/equipment_web_link_launcher.dart';
import 'package:submersion/features/equipment/presentation/providers/catalogue_gear_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// A light record for the browser's tests.
EquipmentCatalogueRecord catalogueLight(
  String id,
  String maker,
  String model, {
  Map<String, Object> attributes = const {},
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: maker,
  model: model,
  type: EquipmentType.light,
  attributes: attributes,
);

EquipmentCatalogue catalogueOf(List<EquipmentCatalogueRecord> records) =>
    EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 30),
        records: records,
      ),
    );

/// What a pumped catalogue page recorded.
class CatalogueHarness {
  final List<String> pushed = [];
  final List<Uri> launched = [];
  late GoRouter router;
}

/// Pumps the app's catalogue routes at [location], at [size], in [locale],
/// over [catalogue], with [gear] as the diver's linked items. Other addresses
/// the pages push are recorded and shown as a stand-in page.
Future<CatalogueHarness> pumpCatalogueRoute(
  WidgetTester tester, {
  required EquipmentCatalogue catalogue,
  String location = '/equipment/catalogue',
  Size size = const Size(390, 844),
  Map<String, List<EquipmentItem>> gear = const {},
  AppSettings settings = const AppSettings(),
  Object? catalogueOverride,
  Locale locale = const Locale('en'),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final harness = CatalogueHarness();
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(settings),
  );
  harness.router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/equipment',
        builder: (_, _) => const Scaffold(body: Text('EQUIPMENT')),
        routes: [
          ...catalogueBrowserRoutes(),
          GoRoute(
            path: 'new',
            builder: (_, state) {
              harness.pushed.add(state.uri.toString());
              return Scaffold(body: Text('NEW ${state.uri.query}'));
            },
          ),
          GoRoute(
            path: ':equipmentId',
            builder: (_, state) {
              harness.pushed.add(state.uri.toString());
              return Scaffold(
                body: Text('ITEM ${state.pathParameters['equipmentId']}'),
              );
            },
          ),
        ],
      ),
    ],
  );
  addTearDown(harness.router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        catalogueOverride ??
            equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
        catalogueGearByRecordProvider.overrideWith((ref) async => gear),
        equipmentWebLinkLaunchProvider.overrideWithValue((uri) async {
          harness.launched.add(uri);
          return true;
        }),
        packageInfoProvider.overrideWith(
          (ref) async => PackageInfo(
            appName: 'Submersion',
            packageName: 'app.submersion',
            version: '1.8.8',
            buildNumber: '1',
          ),
        ),
      ].cast(),
      child: MaterialApp.router(
        routerConfig: harness.router,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

/// Pumps [child] alone over [catalogue], for a page shown outside the
/// router (pick mode).
Future<CatalogueHarness> pumpCatalogueWidget(
  WidgetTester tester, {
  required EquipmentCatalogue catalogue,
  required Widget child,
  Size size = const Size(390, 844),
  Map<String, List<EquipmentItem>> gear = const {},
  List<Object> extraOverrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final harness = CatalogueHarness();
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
        catalogueGearByRecordProvider.overrideWith((ref) async => gear),
        equipmentWebLinkLaunchProvider.overrideWithValue((uri) async {
          harness.launched.add(uri);
          return true;
        }),
        packageInfoProvider.overrideWith(
          (ref) async => PackageInfo(
            appName: 'Submersion',
            packageName: 'app.submersion',
            version: '1.8.8',
            buildNumber: '1',
          ),
        ),
        ...extraOverrides,
      ].cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}
