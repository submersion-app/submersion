import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_dive_statistics.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_detail_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/weather/data/repositories/site_forecast_repository.dart';
import 'package:submersion/features/weather/presentation/providers/site_forecast_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/site_weather_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The weather card's place on the site page (issue #6022): there with a
/// position, and never asking for a forecast nobody is looking at.
const _place = GeoPoint(12.083, -68.283);

void main() {
  late List<GeoPoint> asked;

  setUp(() => asked = []);

  Future<void> pump(
    WidgetTester tester, {
    GeoPoint? location = _place,
    WaterType? waterType = WaterType.salt,
    FutureOr<List<SiteTypeEntity>> types = const [],
    bool weatherVisible = true,
    DiveDetailLayout layout = DiveDetailLayout.detailed,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 1400);
    addTearDown(tester.view.reset);

    final site = DiveSite(
      id: 'site-1',
      name: 'Salt Pier',
      location: location,
      waterType: waterType,
    );
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        AppSettings(
          siteDetailLayout: layout,
          // The other cards that look a position up are not under test.
          siteDetailSections: [
            for (final s in SiteDetailSectionConfig.defaultSections)
              s.copyWith(
                visible:
                    s.id == SiteDetailSectionId.notes ||
                    s.id == SiteDetailSectionId.weather && weatherVisible,
              ),
          ],
        ),
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              Scaffold(body: SiteDetailPage(siteId: site.id, embedded: true)),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          validatedCurrentDiverIdProvider.overrideWith((_) async => null),
          ...overrides,
          siteProvider(site.id).overrideWith((_) async => site),
          siteLogbookDiveCountProvider(site.id).overrideWith((_) async => 0),
          siteDiveStatisticsProvider(
            site.id,
          ).overrideWith((_) async => const SiteDiveStatistics(diveCount: 0)),
          siteTypesForSiteProvider(site.id).overrideWith((_) => types),
          tagsForSiteProvider(site.id).overrideWith((_) async => const <Tag>[]),
          siteForecastProvider.overrideWith((ref, place) {
            asked.add(place.location);
            return Stream.value(
              const SiteForecastSnapshot(weatherFailed: true),
            );
          }),
        ].cast<Override>(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    // Never pumpAndSettle: the map's tile layer animates while it is up.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  SiteWeatherSection card(WidgetTester tester) =>
      tester.widget(find.byType(SiteWeatherSection));

  testWidgets('a site with a position shows it and asks for its forecast', (
    tester,
  ) async {
    await pump(tester);

    expect(find.byType(SiteWeatherSection), findsOneWidget);
    expect(asked, [_place]);
  });

  testWidgets('a cenote with no water type counts as fresh water', (
    tester,
  ) async {
    // The marine service answers a cenote near the coast with sea waves.
    final types = Completer<List<SiteTypeEntity>>();
    await pump(tester, waterType: null, types: types.future);
    expect(
      find.byType(SiteWeatherSection),
      findsNothing,
      reason: 'the types are not known yet',
    );

    types.complete([SiteTypeEntity.create(id: 'cenote', name: 'Cenote')]);
    await tester.pump();
    await tester.pump();

    expect(card(tester).waterType, WaterType.fresh);
    expect(card(tester).enclosed, isTrue);
  });

  testWidgets('a reef with no water type stays unknown', (tester) async {
    await pump(
      tester,
      waterType: null,
      types: [SiteTypeEntity.create(id: 'reef', name: 'Reef')],
    );

    expect(card(tester).waterType, isNull);
    expect(card(tester).enclosed, isFalse);
  });

  for (final (water, type, enclosed) in [
    (WaterType.fresh, 'quarry', true),
    (WaterType.fresh, 'lake', false),
    (WaterType.brackish, 'cenote', true),
    (WaterType.salt, 'lake', true),
    (WaterType.salt, 'reef', false),
  ]) {
    testWidgets('a site recorded as ${water.name} water, of type $type', (
      tester,
    ) async {
      await pump(
        tester,
        waterType: water,
        types: [SiteTypeEntity.create(id: type, name: type)],
      );

      expect(card(tester).waterType, water);
      expect(card(tester).enclosed, enclosed);
    });
  }

  testWidgets('a site without a position has no card', (tester) async {
    await pump(tester, location: null);

    expect(find.text('Weather'), findsNothing);
    expect(asked, isEmpty);
  });

  testWidgets('hidden, it asks for nothing', (tester) async {
    await pump(tester, weatherVisible: false);

    expect(find.byType(SiteWeatherSection), findsNothing);
    expect(asked, isEmpty);
  });

  testWidgets('folded in the list layout, it asks only once unfolded', (
    tester,
  ) async {
    await pump(tester, layout: DiveDetailLayout.list);
    expect(find.text('Weather'), findsOneWidget);
    expect(asked, isEmpty);

    await tester.tap(find.text('Weather'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.byType(SiteWeatherSection), findsOneWidget);
    expect(asked, hasLength(1));
  });
}
