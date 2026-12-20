import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/compact_buddy_list_tile.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_list_content.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/courses/presentation/widgets/course_card.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/compact_dive_center_list_tile.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_list_tile.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/compact_site_list_tile.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/item_shares_providers.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/providers/document_providers.dart';
import 'package:submersion/features/documents/presentation/widgets/document_tile.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/compact_equipment_list_tile.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_set_tile.dart';
import 'package:submersion/features/global_search/domain/global_search_models.dart';
import 'package:submersion/features/global_search/presentation/providers/global_search_providers.dart';
import 'package:submersion/features/global_search/presentation/providers/global_search_record_providers.dart';
import 'package:submersion/features/global_search/presentation/widgets/global_search_rows.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_track_list_tile.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/seen_species_tile.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_catalog_tile.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_list_row.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_list.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/compact_trip_list_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

class _StubSettings extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _StubSettings() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

late SharedPreferences _prefs;

class _WholeListRead implements Exception {}

final _now = DateTime(2026, 10, 30);

const _site = DiveSite(id: 'x', name: 'Salt Pier');
final _trip = Trip(
  id: 'x',
  name: 'Bonaire',
  startDate: _now,
  endDate: _now,
  createdAt: _now,
  updatedAt: _now,
);
const _species = Species(
  id: 'x',
  commonName: 'Whale Shark',
  category: SpeciesCategory.shark,
);
final _document = Document(
  id: 'x',
  diverId: 'me',
  owner: const DocumentOwner.personal(),
  type: DocumentType.insurance,
  title: 'DAN',
  createdAt: _now,
  updatedAt: _now,
);

Widget _host(
  GlobalSearchKind kind, {
  List<String> ids = const ['x'],
  ValueChanged<String>? onOpen,
  List<SeenSpecies> seen = const [],
  List<DocumentListEntry>? documents,
  List<Diver> divers = const [],
  Set<String> sharedSites = const {},
  Future<List<BuddyWithDiveCount>> Function()? buddies,
  List<DivePlanSummary>? plans,
  List<EquipmentItem> equipment = const [
    EquipmentItem(id: 'x', name: 'Primary', type: EquipmentType.regulator),
  ],
  Future<void>? extras,
  List<Species> species = const [_species],
  Locale locale = const Locale('en'),
}) => ProviderScope(
  overrides: [
    sharedPreferencesProvider.overrideWithValue(_prefs),
    settingsProvider.overrideWith((ref) => _StubSettings()),
    certificationCatalogSyncProvider.overrideWithValue(
      CertificationCatalog.builtInOnly,
    ),
    allDiversProvider.overrideWith((ref) async => divers),
    itemIdsWithSharesProvider.overrideWith(
      (ref, kind) async =>
          kind == SharedItemKind.site ? sharedSites : const <String>{},
    ),
    // A section reads its own few records (#4247), never its whole list.
    ...[
      sitesWithCountsProvider,
      allTripsWithStatsProvider,
      allEquipmentProvider,
      equipmentSetsProvider,
      allBuddiesWithDiveCountProvider,
      allDiveCentersProvider,
      diveCenterDiveCountsProvider,
      allCertificationsProvider,
      allCoursesProvider,
      allSpeciesProvider,
      seenSpeciesProvider,
      speciesCoverMediaProvider,
      allDocumentsProvider,
      divePlanSummariesProvider,
      gpsTracksProvider,
      allNavTracksProvider,
    ].map((list) => list.overrideWith((ref) => throw _WholeListRead())),
    tagsByItemProvider.overrideWith((ref, scope) => throw _WholeListRead()),
    globalSearchDivesProvider.overrideWith(
      (ref, key) async => [
        DiveSummary(
          id: 'x',
          dateTime: _now,
          maxDepth: 30,
          diveNumber: 12,
          sortTimestamp: _now.millisecondsSinceEpoch,
        ),
      ],
    ),
    globalSearchSitesProvider.overrideWith(
      (ref, key) async => [const SiteWithDiveCount(site: _site, diveCount: 4)],
    ),
    globalSearchTripsProvider.overrideWith(
      (ref, key) async => [TripWithStats(trip: _trip, diveCount: 3)],
    ),
    globalSearchEquipmentProvider.overrideWith((ref, key) async => equipment),
    globalSearchEquipmentSetsProvider.overrideWith(
      (ref, key) async => [
        EquipmentSet(id: 'x', name: 'Cold', createdAt: _now, updatedAt: _now),
      ],
    ),
    globalSearchBuddiesProvider.overrideWith(
      (ref, key) =>
          buddies?.call() ??
          [
            BuddyWithDiveCount(
              buddy: Buddy(
                id: 'x',
                name: 'Robin',
                createdAt: _now,
                updatedAt: _now,
              ),
              diveCount: 2,
            ),
          ],
    ),
    globalSearchDiveCentersProvider.overrideWith(
      (ref, key) async => [
        DiveCenter(id: 'x', name: 'Reef', createdAt: _now, updatedAt: _now),
      ],
    ),
    globalSearchDiveCenterCountsProvider.overrideWith((ref, key) async {
      await extras;
      return {for (final id in key.split(',')) id: 5};
    }),
    globalSearchCertificationsProvider.overrideWith(
      (ref, key) async => [
        Certification(
          id: 'x',
          name: 'Rescue',
          agency: 'padi',
          createdAt: _now,
          updatedAt: _now,
        ),
      ],
    ),
    globalSearchCoursesProvider.overrideWith(
      (ref, key) async => [
        Course(
          id: 'x',
          diverId: 'me',
          name: 'Ecology',
          agency: 'padi',
          startDate: _now,
          createdAt: _now,
          updatedAt: _now,
        ),
      ],
    ),
    globalSearchSpeciesProvider.overrideWith((ref, key) async => species),
    globalSearchSeenSpeciesProvider.overrideWith((ref, key) async {
      await extras;
      return {for (final entry in seen) entry.species.id: entry};
    }),
    globalSearchSpeciesCoversProvider.overrideWith((ref, key) async {
      await extras;
      return const {};
    }),
    globalSearchDocumentsProvider.overrideWith(
      (ref, key) async => documents ?? [DocumentListEntry(_document, null, 0)],
    ),
    globalSearchDocumentTagsProvider.overrideWith((ref, key) async {
      await extras;
      return const <String, List<Tag>>{};
    }),
    globalSearchDivePlansProvider.overrideWith(
      (ref, key) async =>
          plans ??
          [
            DivePlanSummary(
              id: 'x',
              name: 'Deep',
              updatedAt: _now,
              maxDepth: 45,
            ),
          ],
    ),
    globalSearchGpsTracksProvider.overrideWith(
      (ref, key) async => const [
        GpsTrack(id: 'x', startTime: 1000, endTime: 2000),
      ],
    ),
    globalSearchUnderwaterRoutesProvider.overrideWith(
      (ref, key) async => [
        NavTrack(
          id: 'x',
          source: NavTrackSource.seacraftEnc,
          startTime: 1000,
          endTime: 2000,
          pointCount: 0,
          createdAt: _now,
          updatedAt: _now,
        ),
      ],
    ),
  ],
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        child: GlobalSearchRows(kind: kind, ids: ids, onOpen: onOpen ?? (_) {}),
      ),
    ),
  ),
);

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  final tiles = <GlobalSearchKind, Type>{
    GlobalSearchKind.dives: CompactDiveListTile,
    GlobalSearchKind.sites: CompactSiteListTile,
    GlobalSearchKind.trips: CompactTripListTile,
    GlobalSearchKind.equipment: CompactEquipmentListTile,
    GlobalSearchKind.equipmentSets: EquipmentSetTile,
    GlobalSearchKind.buddies: CompactBuddyListTile,
    GlobalSearchKind.diveCenters: CompactDiveCenterListTile,
    GlobalSearchKind.certifications: CertificationListTile,
    GlobalSearchKind.courses: CourseCard,
    GlobalSearchKind.species: SpeciesCatalogTile,
    GlobalSearchKind.documents: DocumentTile,
    GlobalSearchKind.divePlans: SavedPlanTile,
    GlobalSearchKind.gpsTracks: GpsTrackListTile,
    GlobalSearchKind.underwaterRoutes: NavTrackListRow,
  };

  test('every kind has a row to check', () {
    expect(tiles.keys.toSet(), GlobalSearchKind.values.toSet());
  });

  for (final MapEntry(key: kind, value: tile) in tiles.entries) {
    testWidgets('$kind draws its own list\'s row and opens it', (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(_host(kind, onOpen: opened.add));
      await tester.pump();
      await tester.pump();

      expect(find.byType(tile), findsOneWidget);
      await tester.tap(find.byType(tile));
      expect(opened, ['x']);
    });
  }

  testWidgets('identical gear is told apart as the Equipment list does', (
    tester,
  ) async {
    EquipmentItem pouch(String id, String serial) => EquipmentItem(
      id: id,
      name: 'Pouches',
      type: EquipmentType.other,
      brand: 'Palantic',
      model: 'Drop-Bottom',
      serialNumber: serial,
    );
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.equipment,
        ids: const ['a', 'b'],
        equipment: [pouch('a', 'X1'), pouch('b', 'X2')],
      ),
    );
    await tester.pump();
    await tester.pump();

    // Labelled as one list (#1549): the serial that differs is shown.
    expect(find.text('Palantic Drop-Bottom · S/N X1'), findsOneWidget);
    expect(find.text('Palantic Drop-Bottom · S/N X2'), findsOneWidget);
  });

  testWidgets('a catalog species lines up with logged species rows', (
    tester,
  ) async {
    await tester.pumpWidget(_host(GlobalSearchKind.species));
    await tester.pump();
    await tester.pump();

    // The leading box is as wide as a logged species' thumbnail, so the
    // names of both kinds start at the same place.
    final icon = find.byType(SpeciesCatalogIcon);
    expect(icon, findsOneWidget);
    final box = find.ancestor(of: icon, matching: find.byType(SizedBox)).first;
    expect(tester.getSize(box).width, kSeenSpeciesThumbSize);
  });

  testWidgets('a logged species reads as the logbook does', (tester) async {
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.species,
        seen: [
          SeenSpecies(
            species: _species,
            totalSightings: 3,
            diveCount: 2,
            siteCount: 1,
            firstSeen: _now,
            lastSeen: _now,
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(SeenSpeciesTile), findsOneWidget);
    expect(find.byType(SpeciesCatalogTile), findsNothing);
  });

  // What a row shows beside its record (a center's dive count, a species'
  // sightings and cover, a document's tags) is read with the records, and a
  // row waits for it, so it is drawn once rather than redrawn as it arrives.
  for (final MapEntry(key: kind, value: tile) in {
    GlobalSearchKind.diveCenters: CompactDiveCenterListTile,
    GlobalSearchKind.species: SeenSpeciesTile,
    GlobalSearchKind.documents: DocumentTile,
  }.entries) {
    testWidgets('$kind draws its rows once, with their extras', (tester) async {
      final extras = Completer<void>();
      await tester.pumpWidget(
        _host(
          kind,
          extras: extras.future,
          seen: [
            SeenSpecies(
              species: _species,
              totalSightings: 3,
              diveCount: 2,
              siteCount: 1,
              firstSeen: _now,
              lastSeen: _now,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(tile), findsNothing);
      expect(find.byType(SpeciesCatalogTile), findsNothing);

      extras.complete();
      await tester.pump();
      await tester.pump();

      expect(find.byType(tile), findsOneWidget);
    });
  }

  testWidgets('a document names the certification it is filed under', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.documents,
        documents: [
          DocumentListEntry(
            _document,
            '',
            0,
            certification: (name: 'Rescue Diver', agency: 'padi', level: null),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Rescue Diver'), findsOneWidget);
  });

  testWidgets('keeps the order the search found them in', (tester) async {
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.buddies,
        ids: const ['b', 'a'],
        buddies: () async => [
          for (final id in const ['a', 'b'])
            BuddyWithDiveCount(
              buddy: Buddy(
                id: id,
                name: 'Buddy $id',
                createdAt: _now,
                updatedAt: _now,
              ),
              diveCount: 0,
            ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester.getTopLeft(find.text('Buddy b')).dy,
      lessThan(tester.getTopLeft(find.text('Buddy a')).dy),
    );
  });

  // Issue #656: species are found in the order of their stored English
  // names; the rows follow the names they show.
  testWidgets('species read in the order of their shown names', (tester) async {
    Species shark(String id, String name) => Species(
      id: id,
      commonName: name,
      category: SpeciesCategory.shark,
      isBuiltIn: true,
    );
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.species,
        locale: const Locale('de'),
        ids: const ['sp_great_white_shark', 'sp_nurse_shark', 'sp_whale_shark'],
        species: [
          shark('sp_great_white_shark', 'Great White Shark'),
          shark('sp_nurse_shark', 'Nurse Shark'),
          shark('sp_whale_shark', 'Whale Shark'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Atlantischer Ammenhai'), lessThan(top('Walhai')));
    expect(top('Walhai'), lessThan(top('Weißer Hai')));
  });

  testWidgets('a saved series is one row, opening on the dive found', (
    tester,
  ) async {
    DivePlanSummary dive(String id, int index) => DivePlanSummary(
      id: id,
      name: 'Reef day',
      updatedAt: _now,
      seriesId: 's',
      seriesIndex: index,
      maxDepth: 20.0 + index,
    );
    String? opened;
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.divePlans,
        ids: const ['b', 'c'],
        plans: [dive('a', 0), dive('b', 1), dive('c', 2)],
        onOpen: (id) => opened = id,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(SavedPlanTile), findsOneWidget);
    expect(find.textContaining('3 dives'), findsOneWidget);
    await tester.tap(find.byType(SavedPlanTile));
    expect(opened, 'b');
  });

  testWidgets('leaves out a record that has just gone', (tester) async {
    await tester.pumpWidget(
      _host(GlobalSearchKind.sites, ids: const ['x', 'gone']),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(CompactSiteListTile), findsOneWidget);
  });

  testWidgets('shows the shared badge a household would see', (tester) async {
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.sites,
        divers: [
          Diver(id: 'a', name: 'A', createdAt: _now, updatedAt: _now),
          Diver(id: 'b', name: 'B', createdAt: _now, updatedAt: _now),
        ],
        sharedSites: const {'x'},
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester
          .widget<CompactSiteListTile>(find.byType(CompactSiteListTile))
          .showSharedBadge,
      isTrue,
    );
  });

  testWidgets('holds their place while the records load', (tester) async {
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.buddies,
        ids: const ['a', 'b'],
        buddies: () => Future.delayed(const Duration(days: 1), () => const []),
      ),
    );

    expect(find.byType(CompactBuddyListTile), findsNothing);
    expect(tester.getSize(find.byType(GlobalSearchRows)).height, 144);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(days: 2));
  });

  testWidgets('says so when the records fail to load', (tester) async {
    await tester.pumpWidget(
      _host(
        GlobalSearchKind.buddies,
        buddies: () async => throw StateError('boom'),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Search failed. Please try again.'), findsOneWidget);
  });
}
