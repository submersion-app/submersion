import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/marine_life/presentation/helpers/species_cover_folder_picker.dart';
import 'package:submersion/features/query/presentation/providers/entity_search_providers.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_page.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_browse_prefs_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_header.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_line.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_summary_pane.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_category_chips.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_master_pane.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_query_providers.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/media_widget_harness.dart';

final _whaleShark = SeenSpecies(
  species: const Species(
    id: 'sp_whale_shark',
    commonName: 'Whale Shark',
    scientificName: 'Rhincodon typus',
    category: SpeciesCategory.shark,
    isBuiltIn: true,
  ),
  totalSightings: 5,
  diveCount: 4,
  siteCount: 2,
  firstSeen: DateTime(2023, 5, 1),
  lastSeen: DateTime(2024, 1, 15),
);

final _turtle = SeenSpecies(
  species: const Species(
    id: 'sp_green_sea_turtle',
    commonName: 'Green Sea Turtle',
    scientificName: 'Chelonia mydas',
    category: SpeciesCategory.turtle,
    isBuiltIn: true,
  ),
  totalSightings: 3,
  diveCount: 3,
  siteCount: 1,
  firstSeen: DateTime(2023, 8, 1),
  lastSeen: DateTime(2024, 6, 1),
);

/// A group of animals (issue #5692).
SeenSpecies _group(
  String id,
  String name, {
  SpeciesCategory category = SpeciesCategory.invertebrate,
}) => _turtle.copyWith(
  species: Species(id: id, commonName: name, category: category, isGroup: true),
);

GoRouter _router() => GoRouter(
  initialLocation: '/species',
  routes: [
    GoRoute(
      path: '/species',
      builder: (context, state) => const SpeciesPage(),
      routes: [
        GoRoute(
          path: 'manage',
          builder: (context, state) =>
              const Scaffold(body: Text('MANAGE PAGE')),
        ),
        GoRoute(
          path: 'map',
          builder: (context, state) => const Scaffold(body: Text('MAP PAGE')),
        ),
        GoRoute(
          path: 'practice',
          builder: (context, state) =>
              const Scaffold(body: Text('PRACTICE PAGE')),
        ),
        GoRoute(
          path: 'covers-from-folder',
          builder: (context, state) =>
              Scaffold(body: Text('COVERS ${state.extra}')),
        ),
        GoRoute(
          path: ':speciesId',
          builder: (context, state) => Scaffold(
            body: Text('DETAIL ${state.pathParameters['speciesId']}'),
          ),
        ),
      ],
    ),
  ],
);

Future<void> _pumpPage(
  WidgetTester tester,
  List<SeenSpecies> entries, {
  Locale locale = const Locale('en'),
  Map<String, MediaItem> covers = const {},
  List<Override> extra = const [],
  VoidCallback? onBestCrops,
  bool settle = true,
  SpeciesGroupBy groupBy = SpeciesGroupBy.none,
  String? storedGroupBy,
  Override? seen,
}) async {
  final overrides = await getBaseOverrides();
  // Most tests read one grid in sort order; the default groups by category.
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(kSpeciesGroupByKey, storedGroupBy ?? groupBy.name);
  await tester.pumpWidget(
    testAppRouter(
      router: _router(),
      locale: locale,
      overrides: [
        ...overrides,
        mediaResolverOverride(),
        seen ?? seenSpeciesProvider.overrideWith((ref) async => entries),
        speciesCoverMediaProvider.overrideWith((ref) async => covers),
        speciesBestCropsProvider.overrideWith((ref) async {
          onBestCrops?.call();
          return const <String, SpeciesCrop>{};
        }),
        speciesCoverCropsProvider.overrideWith(
          (ref) async => const <String, SpeciesCrop>{},
        ),
        speciesCoverPhotosProvider.overrideWith(
          (ref) async => const <String, MediaItem>{},
        ),
        speciesPracticeStatesProvider.overrideWith((ref) async => const {}),
        speciesPlacesProvider.overrideWith(
          (ref) async => const SpeciesPlaces(
            tripsBySpecies: {},
            sitesBySpecies: {},
            firstTripBySpecies: {},
            firstSiteBySpecies: {},
          ),
        ),
        ...extra,
      ],
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
}

/// Where [text] reads in the grid: by row, then left to right. Measured
/// from its plate: a plate's text sits at its foot, so a two-line name
/// starts higher than a one-line name in the same row.
double _top(WidgetTester tester, String text) {
  final plate = find.ancestor(
    of: find.text(text),
    matching: find.byType(SpeciesCard),
  );
  final at = tester.getTopLeft(
    plate.evaluate().isEmpty ? find.text(text) : plate,
  );
  return at.dy * 10000 + at.dx;
}

void main() {
  testWidgets('lists seen species, with their counts on the chips', (
    tester,
  ) async {
    await _pumpPage(tester, [_whaleShark, _turtle]);

    expect(find.text('Whale Shark'), findsOneWidget);
    expect(find.text('Green Sea Turtle'), findsOneWidget);
    expect(find.text('All 2'), findsOneWidget);
    expect(find.text('Shark 1'), findsOneWidget);
    expect(find.text('Turtle 1'), findsOneWidget);
    // Only the categories the diver has seen.
    expect(find.textContaining('Fish'), findsNothing);
    expect(find.text('2 species · 8 sightings'), findsNothing);
  });

  testWidgets('with no model it offers the download (#4773)', (tester) async {
    await _pumpPage(
      tester,
      [_whaleShark],
      extra: [speciesDownloadPromptProvider.overrideWithValue(true)],
    );
    expect(
      find.byKey(const ValueKey('species_download_prompt')),
      findsOneWidget,
    );
  });

  testWidgets('sorts by most dives by default', (tester) async {
    await _pumpPage(tester, [_turtle, _whaleShark]);

    expect(
      _top(tester, 'Whale Shark'),
      lessThan(_top(tester, 'Green Sea Turtle')),
    );
  });

  /// Answers a typed word the way the database would: the species whose
  /// name contains it.
  Override idsByName(List<SeenSpecies> entries) =>
      entityQueryIdsProvider.overrideWith((ref, key) async {
        final node = key.query;
        if (node is! TextNode) return const <String>{};
        return {
          for (final e in entries)
            if (node.words.every(
              (w) => e.species.commonName.toLowerCase().contains(w),
            ))
              e.species.id,
        };
      });

  Future<void> typeInto(WidgetTester tester, String text) async {
    await openSearch(tester);
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.pump(kEntitySearchDebounce);
    await tester.pumpAndSettle();
  }

  testWidgets('typing narrows the list and clearing restores it', (
    tester,
  ) async {
    final entries = [_whaleShark, _turtle];
    await _pumpPage(tester, entries, extra: [idsByName(entries)]);

    await typeInto(tester, 'turtle');
    expect(find.text('Whale Shark'), findsNothing);
    expect(find.text('Green Sea Turtle'), findsOneWidget);
    // The chips count what the search keeps.
    expect(find.text('All 1'), findsOneWidget);
    expect(find.text('Turtle 1'), findsOneWidget);
    expect(find.text('Shark 1'), findsNothing);

    // The field's own clear, not the chip's delete icon.
    await tester.tap(
      find.descendant(
        of: find.byType(TextField),
        matching: find.byIcon(Icons.clear),
      ),
    );
    await tester.pump();
    await tester.pump(kEntitySearchDebounce);
    await tester.pumpAndSettle();
    expect(find.text('Whale Shark'), findsOneWidget);
    expect(find.text('Green Sea Turtle'), findsOneWidget);
  });

  testWidgets('shows the empty state when nothing has been logged', (
    tester,
  ) async {
    await _pumpPage(tester, const []);

    expect(find.text('No species yet'), findsOneWidget);
    // Search stays one tap away, as on every other list.
    expect(
      find.byKey(const ValueKey('entity-search-action-species')),
      findsOneWidget,
    );
  });

  testWidgets('shows the no-match state for a query nothing matches', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      [_whaleShark],
      extra: [
        idsByName([_whaleShark]),
      ],
    );

    await typeInto(tester, 'zzz');
    // The query's no-match state, as a filter sheet query shows it.
    expect(find.byType(QueryNoMatchState), findsOneWidget);
  });

  void phoneWidth(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('groups of animals (issue #5692)', () {
    const section = ValueKey('species_groups_section');
    const note = 'Not counted as species';
    double top(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text)).dy;
    void tall(WidgetTester tester) {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    final lobster = _group('g1', 'Lobster');

    testWidgets('groups sit after the species with their note', (tester) async {
      tall(tester);
      await _pumpPage(tester, [lobster, _whaleShark]);

      expect(find.byKey(section), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(top(tester, 'Whale Shark'), lessThan(top(tester, 'Groups')));
      expect(top(tester, 'Groups'), lessThan(top(tester, 'Lobster')));
      expect(find.text('All 1'), findsOneWidget);
    });

    testWidgets('no group logged, no section', (tester) async {
      tall(tester);
      await _pumpPage(tester, [_whaleShark]);
      expect(find.byKey(section), findsNothing);
    });

    testWidgets('only groups shows the section, and no 0 species', (
      tester,
    ) async {
      tall(tester);
      await _pumpPage(tester, [lobster]);

      expect(find.byKey(section), findsOneWidget);
      expect(find.text('Lobster'), findsOneWidget);
      expect(find.text('No species match'), findsNothing);
      expect(find.textContaining('0 species'), findsNothing);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Life list'), findsOneWidget);
    });

    testWidgets('a group only category keeps a chip without a number, and '
        'narrows to its groups', (tester) async {
      tall(tester);
      await _pumpPage(tester, [lobster, _whaleShark]);

      await tester.ensureVisible(find.text('Invertebrate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invertebrate'));
      await tester.pumpAndSettle();
      expect(find.text('Lobster'), findsOneWidget);
      expect(find.text('Whale Shark'), findsNothing);

      await tester.ensureVisible(find.text('Shark 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shark 1'));
      await tester.pumpAndSettle();
      expect(find.byKey(section), findsNothing);
      expect(find.text('Whale Shark'), findsOneWidget);
    });

    testWidgets('grouped by year, groups stay in one last section', (
      tester,
    ) async {
      tall(tester);
      await _pumpPage(tester, [
        lobster,
        _whaleShark,
        _turtle,
      ], groupBy: SpeciesGroupBy.firstSeen);
      expect(find.byKey(section), findsOneWidget);
      expect(find.text('Lobster'), findsOneWidget);
      expect(top(tester, 'Green Sea Turtle'), lessThan(top(tester, 'Groups')));
      // The year heading counts its species alone.
      expect(find.text('2 species'), findsOneWidget);
    });
  });

  testWidgets('tapping a species opens its detail page', (tester) async {
    phoneWidth(tester);
    await _pumpPage(tester, [_whaleShark]);

    await tester.tap(find.text('Whale Shark'));
    await tester.pumpAndSettle();
    expect(find.text('DETAIL sp_whale_shark'), findsOneWidget);
  });

  testWidgets('2,000 species build lazily on a phone', (tester) async {
    phoneWidth(tester);
    final many = [
      for (var i = 0; i < 2000; i++)
        _whaleShark.copyWith(
          species: Species(
            id: 's$i',
            commonName: 'Species $i',
            category: SpeciesCategory.fish,
          ),
        ),
    ];
    await _pumpPage(tester, many);

    expect(tester.takeException(), isNull);
    expect(tester.widgetList(find.byType(SpeciesCard)).length, lessThan(100));
  });

  testWidgets('a diver switch shows the spinner, not the last diver\'s list', (
    tester,
  ) async {
    // The life list follows the diver, as the real one does through
    // currentDiverIdProvider; the second diver's list never arrives here.
    final diver = StateProvider<int>((ref) => 1);
    final pending = Completer<List<SeenSpecies>>();
    await _pumpPage(
      tester,
      const [],
      seen: seenSpeciesProvider.overrideWith(
        (ref) => ref.watch(diver) == 1
            ? Future.value([_whaleShark])
            : pending.future,
      ),
    );
    expect(find.text('Whale Shark'), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(SpeciesPage)),
    ).read(diver.notifier).state = 2;
    await tester.pump();

    expect(find.text('Whale Shark'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a phone has one line of totals above the grid, not tiles', (
    tester,
  ) async {
    phoneWidth(tester);
    await _pumpPage(tester, [_whaleShark, _turtle]);

    expect(find.byType(LifeListHeader), findsNothing);
    expect(find.byType(LifeListLine), findsOneWidget);
    expect(find.byType(MasterDetailScaffold), findsNothing);
    expect(find.byType(LifeListSummaryPane), findsNothing);
    expect(
      tester.getTopLeft(find.byType(LifeListLine)).dy,
      lessThan(tester.getTopLeft(find.byType(SpeciesCard).first).dy),
    );
  });

  testWidgets('the totals line opens the life list as a sheet', (tester) async {
    phoneWidth(tester);
    await _pumpPage(tester, [_whaleShark, _turtle]);

    await tester.tap(find.byKey(const ValueKey('species_life_list_line')));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(LifeListSummaryPane),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a species opened from the sheet closes it and opens', (
    tester,
  ) async {
    phoneWidth(tester);
    await _pumpPage(tester, [_whaleShark, _turtle]);
    await tester.tap(find.byKey(const ValueKey('species_life_list_line')));
    await tester.pumpAndSettle();

    await tester.tap(
      find
          .descendant(
            of: find.byType(LifeListSummaryPane),
            matching: find.byType(SpeciesCard),
          )
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('DETAIL sp_'), findsOneWidget);
  });

  /// Opens the app bar's menu.
  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('species_more_menu')));
    await tester.pumpAndSettle();
  }

  testWidgets('one menu names Practice, the map and the manager', (
    tester,
  ) async {
    await _pumpPage(tester, [_whaleShark]);
    // No bare icons for them in the bar itself.
    expect(find.byIcon(Icons.quiz_outlined), findsNothing);
    expect(find.byIcon(Icons.map_outlined), findsNothing);

    await openMenu(tester);
    for (final (key, label, icon) in [
      ('species_practice', 'Practice naming species', Icons.quiz_outlined),
      ('species_map', 'Species map', Icons.map_outlined),
      ('manage_catalog', 'Manage catalog', Icons.library_books_outlined),
    ]) {
      final item = find.byKey(ValueKey(key));
      expect(item, findsOneWidget, reason: key);
      expect(
        find.descendant(of: item, matching: find.text(label)),
        findsOneWidget,
        reason: key,
      );
      expect(
        find.descendant(of: item, matching: find.byIcon(icon)),
        findsOneWidget,
        reason: key,
      );
    }
  });

  testWidgets('the map item opens the species map', (tester) async {
    await _pumpPage(tester, [_whaleShark]);
    await openMenu(tester);

    await tester.tap(find.byKey(const ValueKey('species_map')));
    await tester.pumpAndSettle();
    expect(find.text('MAP PAGE'), findsOneWidget);
  });

  testWidgets('the practice item opens practice', (tester) async {
    await _pumpPage(tester, [_whaleShark]);
    await openMenu(tester);

    await tester.tap(find.byKey(const ValueKey('species_practice')));
    await tester.pumpAndSettle();
    expect(find.text('PRACTICE PAGE'), findsOneWidget);
  });

  // Covers from a folder (issue #5694).
  group('covers from a folder', () {
    const key = ValueKey('species_covers_from_folder');
    const desktops = TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    });

    Future<void> open(
      WidgetTester tester, {
      required Future<String?> Function() pick,
    }) async {
      await _pumpPage(
        tester,
        [_whaleShark],
        extra: [speciesCoverFolderPickerProvider.overrideWithValue(pick)],
      );
      await openMenu(tester);
    }

    testWidgets('opens the review of the chosen folder', (tester) async {
      await open(tester, pick: () async => 'my pictures');
      expect(find.text('Covers from a folder'), findsOneWidget);
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      expect(find.text('COVERS my pictures'), findsOneWidget);
    }, variant: desktops);

    testWidgets('cancelling the folder dialog stays here', (tester) async {
      await open(tester, pick: () async => null);
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      expect(find.textContaining('COVERS'), findsNothing);
      expect(find.text('Whale Shark'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets(
      'is not offered on a phone',
      (tester) async {
        await open(tester, pick: () async => 'x');
        expect(find.byKey(key), findsNothing);
        expect(find.byKey(const ValueKey('manage_catalog')), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    testWidgets('is not offered in a view-only browser', (tester) async {
      ViewOnlyMode.instance.debugActive = true;
      addTearDown(applyGlobalTestDefaults);
      await open(tester, pick: () async => 'x');
      expect(find.byKey(key), findsNothing);
      expect(find.byKey(const ValueKey('species_map')), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('demo mode explains itself and opens no dialog', (
      tester,
    ) async {
      DemoModeGate.instance.markActive(true);
      addTearDown(() => DemoModeGate.instance.markActive(false));
      var asked = false;
      await open(
        tester,
        pick: () async {
          asked = true;
          return 'x';
        },
      );
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      expect(asked, isFalse);
      expect(find.byType(SnackBar), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  testWidgets('the review banner is one slim line', (tester) async {
    await _pumpPage(
      tester,
      [_whaleShark],
      extra: [
        speciesReviewCountProvider(
          const LogReviewScope(),
        ).overrideWith((ref) async => 14),
      ],
    );
    final banner = find.byKey(const ValueKey('species_review_banner'));
    expect(banner, findsOneWidget);
    expect(tester.getSize(banner).height, lessThanOrEqualTo(48));
  });

  testWidgets('the manage action opens the catalog manager', (tester) async {
    await _pumpPage(tester, [_whaleShark]);

    await openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('manage_catalog')));
    await tester.pumpAndSettle();
    expect(find.text('MANAGE PAGE'), findsOneWidget);
  });

  testWidgets('search matches the localized name', (tester) async {
    await _pumpPage(tester, [_whaleShark, _turtle], locale: const Locale('de'));
    expect(find.text('Walhai'), findsOneWidget);

    await openSearch(tester);
    await tester.enterText(find.byType(TextField), 'walh');
    await tester.pump();
    expect(find.text('Walhai'), findsOneWidget);
    expect(find.text('Green Sea Turtle'), findsNothing);
  });

  testWidgets('cards show the photo only for species that have one', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      [_whaleShark, _turtle],
      covers: {'sp_whale_shark': testMediaItem(id: 'p1', diveId: 'd1')},
    );

    expect(find.byType(MediaItemView), findsOneWidget);
    expect(find.byKey(const ValueKey('species_category_tile')), findsOneWidget);
  });

  testWidgets('group by persists across rebuilds', (tester) async {
    await _pumpPage(tester, [_whaleShark, _turtle]);
    await tester.tap(find.byKey(const ValueKey('species_group_by_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year first seen').last);
    await tester.pumpAndSettle();

    expect(find.text('Group: Year first seen'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SpeciesPage)),
    );
    expect(container.read(speciesGroupByProvider), SpeciesGroupBy.firstSeen);
  });

  testWidgets('no-photo chip filters', (tester) async {
    await _pumpPage(
      tester,
      [_whaleShark, _turtle],
      covers: {'sp_whale_shark': testMediaItem(id: 'p1', diveId: 'd1')},
    );
    expect(find.text('1 without a photo'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('species_no_photo_chip')));
    await tester.pumpAndSettle();

    expect(find.text('Whale Shark'), findsNothing);
    expect(find.text('Green Sea Turtle'), findsOneWidget);
  });

  testWidgets('header ignores the category filter', (tester) async {
    await _pumpPage(tester, [_whaleShark, _turtle]);
    await tester.tap(find.text('Shark 1'));
    await tester.pumpAndSettle();

    expect(find.text('Green Sea Turtle'), findsNothing);
    expect(
      find.text('2 species · 0 new in ${DateTime.now().year}'),
      findsOneWidget,
    );
  });

  testWidgets('600 species build without per-card queries', (tester) async {
    var calls = 0;
    final many = [
      for (var i = 0; i < 600; i++)
        _whaleShark.copyWith(
          species: _whaleShark.species.copyWith(id: 'sp_$i', commonName: 'S$i'),
        ),
    ];
    await _pumpPage(tester, many, onBestCrops: () => calls++);

    expect(calls, 1);
    expect(find.text('All 600'), findsOneWidget);
  });

  group('query (#2365)', () {
    final sharks = ConditionNode(
      FieldPath(['category']),
      QueryOp.eq,
      const EnumValue('shark'),
    );

    testWidgets('the query narrows the sighted species', (tester) async {
      await _pumpPage(
        tester,
        [_whaleShark, _turtle],
        extra: [
          seenSpeciesQueryProvider.overrideWith((ref) => sharks),
          entityQueryIdsProvider.overrideWith(
            (ref, key) async => {'sp_whale_shark'},
          ),
        ],
      );
      expect(find.text('Whale Shark'), findsOneWidget);
      expect(find.text('Green Sea Turtle'), findsNothing);
      expect(
        find.widgetWithText(InputChip, 'category = shark'),
        findsOneWidget,
      );
    });

    testWidgets('a query that keeps nothing shows the no-match state', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        [_whaleShark, _turtle],
        extra: [
          seenSpeciesQueryProvider.overrideWith((ref) => sharks),
          entityQueryIdsProvider.overrideWith((ref, key) async => const {}),
        ],
      );
      expect(find.byType(QueryNoMatchState), findsOneWidget);
    });
  });

  testWidgets('no photo count waits for the pictures', (tester) async {
    await _pumpPage(
      tester,
      [_whaleShark, _turtle],
      extra: [
        speciesPicturesProvider.overrideWith(
          (ref) => Completer<Map<String, SpeciesPicture>>().future,
        ),
      ],
      settle: false,
    );
    expect(find.byKey(const ValueKey('species_no_photo_chip')), findsNothing);
  });

  testWidgets('a fresh install has no grouping', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kSpeciesGroupByKey);
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    expect(container.read(speciesGroupByProvider), SpeciesGroupBy.none);
  });

  testWidgets('search stays hidden until its icon is tapped', (tester) async {
    await _pumpPage(tester, [_whaleShark]);
    expect(find.byType(TextField), findsNothing);

    await openSearch(tester);

    expect(find.byType(TextField), findsOneWidget);
  });

  /// Thirty fish, a shark and a turtle: more than a screen of tiles.
  List<SeenSpecies> manySpecies() => [
    for (var i = 0; i < 30; i++)
      SeenSpecies(
        species: Species(
          id: 'fish_$i',
          commonName: 'Fish $i',
          category: SpeciesCategory.fish,
        ),
        totalSightings: 40 - i,
        diveCount: 40 - i,
        siteCount: 1,
        firstSeen: DateTime(2023, 5, 1),
        lastSeen: DateTime(2024, 1, 15),
      ),
    _whaleShark,
    _turtle,
  ];

  testWidgets('the chips stay put while the list scrolls', (tester) async {
    phoneWidth(tester);
    await _pumpPage(tester, manySpecies());
    final chips = find.byType(SpeciesCategoryChips);
    final before = tester.getTopLeft(chips).dy;
    // A tile's name on screen, not a chip's label (the Fish chip reads
    // 'Fish 30') and not a tile built off screen ahead of the scroll.
    Finder tile(String name) => find
        .ancestor(of: find.text(name), matching: find.byType(SpeciesCard))
        .hitTestable();
    expect(tile('Fish 0'), findsOneWidget);
    expect(tile('Fish 18'), findsNothing);

    await tester.drag(tile('Fish 0'), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(tile('Fish 0'), findsNothing);
    expect(tester.getTopLeft(chips).dy, before);
    expect(tile('Fish 18'), findsOneWidget);
  });

  testWidgets('a category chip narrows the grid, and All restores it', (
    tester,
  ) async {
    await _pumpPage(tester, [_whaleShark, _turtle]);

    await tester.tap(find.text('Turtle 1'));
    await tester.pumpAndSettle();
    expect(find.text('Whale Shark'), findsNothing);
    expect(find.text('Green Sea Turtle'), findsOneWidget);
    // The other chips still say what they would show.
    expect(find.text('Shark 1'), findsOneWidget);
    expect(find.text('All 2'), findsOneWidget);

    await tester.tap(find.text('All 2'));
    await tester.pumpAndSettle();
    expect(find.text('Whale Shark'), findsOneWidget);
  });

  testWidgets('Without photo follows the category, and the categories it', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      [_whaleShark, _turtle],
      covers: {'sp_whale_shark': testMediaItem(id: 'p1', diveId: 'd1')},
    );
    await tester.tap(find.byKey(const ValueKey('species_no_photo_chip')));
    await tester.pumpAndSettle();

    // Only the turtle has no photo: the shark's chip has nothing to show.
    expect(find.text('All 1'), findsOneWidget);
    expect(find.text('Turtle 1'), findsOneWidget);
    expect(find.text('Shark 1'), findsNothing);
    expect(find.text('1 without a photo'), findsOneWidget);
  });

  testWidgets(
    'Without photo stays drawn when the category has none, to turn it off',
    (tester) async {
      await _pumpPage(
        tester,
        [_whaleShark, _turtle],
        covers: {'sp_whale_shark': testMediaItem(id: 'p1', diveId: 'd1')},
      );
      final noPhoto = find.byKey(const ValueKey('species_no_photo_chip'));
      await tester.tap(noPhoto);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turtle 1'));
      await tester.pumpAndSettle();
      expect(find.text('Green Sea Turtle'), findsOneWidget);

      // Off again, on the shark, which has its photo: no number to show.
      await tester.tap(noPhoto);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shark 1'));
      await tester.pumpAndSettle();
      expect(noPhoto, findsNothing);
      expect(find.text('Whale Shark'), findsOneWidget);
    },
  );

  testWidgets('a category and Without photo that keep nothing say so', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      [_whaleShark, _turtle],
      covers: {'sp_whale_shark': testMediaItem(id: 'p1', diveId: 'd1')},
    );
    await tester.tap(find.text('Shark 1'));
    await tester.pumpAndSettle();
    // Reached by state, since the chip has nothing to count on the shark:
    // a photo arriving while the filter is on leaves exactly this.
    final pane = tester.widget<SpeciesMasterPane>(
      find.byType(SpeciesMasterPane),
    );
    pane.onState(pane.state.copyWith(noPhotoOnly: true));
    await tester.pumpAndSettle();

    expect(find.text('No species match your search'), findsOneWidget);
    final noPhoto = find.byKey(const ValueKey('species_no_photo_chip'));
    expect(noPhoto, findsOneWidget);
    expect(find.text('Shark 0'), findsOneWidget);
    await tester.tap(noPhoto);
    await tester.pumpAndSettle();
    expect(find.text('Whale Shark'), findsOneWidget);
  });

  testWidgets('a stored category grouping draws one grid, not shelves', (
    tester,
  ) async {
    await _pumpPage(tester, [_whaleShark, _turtle], storedGroupBy: 'category');

    expect(tester.takeException(), isNull);
    expect(find.text('Group: None'), findsOneWidget);
    expect(find.text('See all'), findsNothing);
    expect(find.byType(SpeciesCard), findsNWidgets(2));
  });
}

Future<void> openSearch(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('entity-search-action-species')));
  await tester.pumpAndSettle();
}
