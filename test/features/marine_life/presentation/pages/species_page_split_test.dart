import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/marine_life/data/services/species_edit_save_service.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_detail_page.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_page.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_browse_prefs_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_map_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_header.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_line.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_summary_pane.dart';
import 'package:submersion/features/marine_life/presentation/widgets/seen_species_tile.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/query/presentation/providers/entity_search_providers.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_header.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/media_widget_harness.dart';
import 'species_detail_page_unlock_harness.dart';

Species _species(String id, String name, SpeciesCategory category) =>
    Species(id: id, commonName: name, category: category);

final _shark = _species('shark', 'Whale Shark', SpeciesCategory.shark);
final _turtle = _species('turtle', 'Green Sea Turtle', SpeciesCategory.turtle);

SeenSpecies _seen(Species species, int dives, DateTime first) => SeenSpecies(
  species: species,
  totalSightings: dives,
  diveCount: dives,
  siteCount: 1,
  firstSeen: first,
  lastSeen: DateTime.utc(2026, 12, 1),
);

final _entries = [
  _seen(_shark, 4, DateTime.utc(2023, 5, 1)),
  _seen(_turtle, 3, DateTime.utc(2024, 8, 1)),
];

/// The stored species, which a save in a pane writes back.
final _store = StateProvider<Map<String, Species>>(
  (ref) => {_shark.id: _shark, _turtle.id: _turtle},
);

late GoRouter _router;

String _location() =>
    _router.routerDelegate.currentConfiguration.uri.toString();

/// Pumps the Species section at [size], with each species' own page served
/// from fakes.
Future<FakeSpeciesRepository> _pump(
  WidgetTester tester, {
  Size size = const Size(1400, 900),
  bool grid = true,
  double? masterWidth,
  double textScale = 1,
  List<SeenSpecies>? entries,
  bool pushed = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final overrides = await getBaseOverrides();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(kSpeciesGroupByKey, SpeciesGroupBy.none.name);
  await prefs.setBool(kSpeciesBrowseGridKey, grid);
  final repository = FakeSpeciesRepository();
  _router = GoRouter(
    initialLocation: pushed ? '/home' : '/species',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) => Scaffold(
          body: TextButton(
            onPressed: () => context.push('/species'),
            child: const Text('OPEN SPECIES'),
          ),
        ),
      ),
      GoRoute(
        path: '/species',
        builder: (context, state) => const SpeciesPage(),
        routes: [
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
  await tester.pumpWidget(
    testAppRouter(
      router: _router,
      locale: const Locale('en'),
      overrides: [
        ...overrides,
        mediaResolverOverride(),
        seenSpeciesProvider.overrideWith((ref) async => entries ?? _entries),
        speciesCoverMediaProvider.overrideWith(
          (ref) async => const <String, MediaItem>{},
        ),
        speciesBestCropsProvider.overrideWith(
          (ref) async => const <String, SpeciesCrop>{},
        ),
        speciesCoverCropsProvider.overrideWith(
          (ref) async => const <String, SpeciesCrop>{},
        ),
        speciesCoverPhotosProvider.overrideWith(
          (ref) async => const <String, MediaItem>{},
        ),
        speciesPracticeStatesProvider.overrideWith((ref) async => const {}),
        // A typed word keeps the species whose name has it, answered a
        // frame later as the database would.
        entityQueryIdsProvider.overrideWith((ref, key) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          final node = key.query;
          if (node is! TextNode) return const <String>{};
          return {
            for (final e in entries ?? _entries)
              if (node.words.every(
                (w) => e.species.commonName.toLowerCase().contains(w),
              ))
                e.species.id,
          };
        }),
        speciesRepositoryProvider.overrideWithValue(repository),
        speciesEditSaveServiceProvider.overrideWith(
          (ref) => _PaneSave(ref.watch(_store.notifier)),
        ),
        if (masterWidth != null)
          masterPaneWidthProvider.overrideWith(
            (ref) => MasterPaneWidthNotifier.unstored(masterWidth),
          ),
        for (final species in [_shark, _turtle]) ...[
          speciesProvider(
            species.id,
          ).overrideWith((ref) async => ref.watch(_store)[species.id]),
          speciesInsightsProvider(
            species.id,
          ).overrideWith((ref) async => SpeciesInsights.empty),
          speciesSightingsProvider(
            species.id,
          ).overrideWith((ref) async => const []),
          mediaForSpeciesProvider(species.id).overrideWith((ref) async => []),
          mediaEntriesForSpeciesProvider(
            species.id,
          ).overrideWith((ref) async => []),
          speciesMapSpeciesPinsProvider(
            species.id,
          ).overrideWith((ref) async => []),
          speciesTagCandidatesProvider(
            species.id,
          ).overrideWith((ref) async => []),
        ],
      ],
    ),
  );
  await tester.pumpAndSettle();
  if (pushed) {
    await tester.tap(find.text('OPEN SPECIES'));
    await tester.pumpAndSettle();
  }
  return repository;
}

class _PaneSave implements SpeciesEditSaveService {
  _PaneSave(this.store);

  final StateController<Map<String, Species>> store;

  @override
  Future<({Species before, Species after})?> save({
    required String speciesId,
    required Species Function(Species stored) apply,
    required Iterable<String> changedCardIds,
    Future<void> Function()? alsoWrite,
    bool alsoWriteIsAChange = false,
  }) async {
    final before = store.state[speciesId]!;
    final after = apply(before);
    store.state = {...store.state, speciesId: after};
    return (before: before, after: after);
  }

  @override
  Future<Species> create({
    required Species species,
    required Iterable<String> changedCardIds,
    Future<void> Function()? alsoWrite,
  }) async => species;
}

Finder _plate(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(SpeciesCard));

Finder _inMaster(Finder finder) => find.descendant(
  of: find.byKey(const Key('master-detail-master-pane')),
  matching: finder,
);

void main() {
  final l = AppLocalizationsEn();

  testWidgets('a wide window opens on the summary with nothing selected', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.byType(LifeListSummaryPane), findsOneWidget);
    expect(find.byType(SpeciesDetailPage), findsNothing);
    expect(_location(), '/species');
  });

  testWidgets('the master pane has no totals header, the summary has it', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.byType(LifeListHeader), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(LifeListSummaryPane),
        matching: find.byType(LifeListHeader),
      ),
      findsOneWidget,
    );
    // The list pane's row reads as the phone's line does.
    final year = DateTime.now().year;
    expect(_inMaster(find.text('2 species · 0 new in $year')), findsOneWidget);
  });

  testWidgets('tapping a plate selects it and shows it in the pane', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();

    expect(_location(), '/species?selected=shark');
    expect(find.textContaining('DETAIL'), findsNothing);
    final page = tester.widget<SpeciesDetailPage>(
      find.byType(SpeciesDetailPage),
    );
    expect(page.speciesId, 'shark');
    expect(page.embedded, isTrue);
    expect(
      tester.widget<SpeciesCard>(_inMaster(_plate('Whale Shark'))).selected,
      isTrue,
    );
  });

  testWidgets('tapping Life list returns to the summary', (tester) async {
    await _pump(tester);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();

    await tester.tap(
      _inMaster(find.byKey(const ValueKey('species_life_list_line'))),
    );
    await tester.pumpAndSettle();

    expect(_location(), '/species');
    expect(find.byType(LifeListSummaryPane), findsOneWidget);
  });

  testWidgets('the life list line says it goes back to the summary', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();

    final line = _inMaster(
      find.byKey(const ValueKey('species_life_list_line')),
    );
    expect(
      tester.getSemantics(line),
      matchesSemantics(
        hint: l.common_hint_backToSummary,
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        label: '2 species · 0 new in ${DateTime.now().year}',
      ),
    );
    expect(
      find.ancestor(of: line, matching: find.byType(Tooltip)),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('tapping a newest addition selects it', (tester) async {
    await _pump(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(LifeListSummaryPane),
        matching: _plate('Green Sea Turtle'),
      ),
    );
    await tester.pumpAndSettle();

    expect(_location(), '/species?selected=turtle');
    expect(find.byType(SpeciesDetailPage), findsOneWidget);
  });

  testWidgets('the sort survives a selection', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('species_sort_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesPage_sort_name).last);
    await tester.pumpAndSettle();

    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();

    // By name, the turtle (G) comes before the shark (W).
    double left(String name) => tester.getTopLeft(_inMaster(_plate(name))).dx;
    expect(left('Green Sea Turtle'), lessThan(left('Whale Shark')));
  });

  testWidgets('deleting the shown species returns to the summary', (
    tester,
  ) async {
    final repository = await _pump(tester);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_detail_menu')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesManage_deleteButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesManage_deleteButton).last);
    await tester.pumpAndSettle();

    expect(repository.deleted, ['shark']);
    expect(_location(), '/species');
    expect(find.byType(LifeListSummaryPane), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsaved edits ask before another species is selected', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        l.recordEdit_editCardTooltip(l.settings_conflict_ref_species),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('species_header_common_name')),
      'Big Shark',
    );
    await tester.pumpAndSettle();

    await tester.tap(_inMaster(_plate('Green Sea Turtle')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(_location(), '/species?selected=shark');
  });

  testWidgets('list mode rows select too', (tester) async {
    await _pump(tester, grid: false);

    await tester.tap(_inMaster(find.text('Green Sea Turtle')));
    await tester.pumpAndSettle();

    expect(_location(), '/species?selected=turtle');
    final rows = tester.widgetList<SeenSpeciesTile>(
      _inMaster(find.byType(SeenSpeciesTile)),
    );
    expect(
      {for (final r in rows) r.entry.species.id: r.selected},
      {'shark': false, 'turtle': true},
    );
  });

  testWidgets('resizing across the breakpoint with a selection', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(500, 900);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(MasterDetailScaffold), findsNothing);
    expect(find.byType(LifeListLine), findsOneWidget);

    tester.view.physicalSize = const Size(1400, 900);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SpeciesDetailPage), findsOneWidget);
  });

  testWidgets('a 280 point master pane at text scale 2 lays out', (
    tester,
  ) async {
    await _pump(tester, masterWidth: 280, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(_inMaster(find.byType(SpeciesCard)), findsWidgets);
  });

  testWidgets('2,000 species build lazily beside the summary', (tester) async {
    final many = [
      for (var i = 0; i < 2000; i++)
        _seen(
          _species('s$i', 'Species $i', SpeciesCategory.fish),
          1 + i % 50,
          DateTime.utc(2000).add(Duration(days: i)),
        ),
    ];
    await _pump(tester, entries: many);

    expect(tester.takeException(), isNull);
    expect(
      tester.widgetList(_inMaster(find.byType(SpeciesCard))).length,
      lessThan(100),
    );
    // The summary's newest additions stop at twelve.
    expect(
      find.descendant(
        of: find.byType(LifeListSummaryPane),
        matching: find.byType(SpeciesCard),
      ),
      findsNWidgets(12),
    );
  });

  testWidgets('a new search keeps the open species and its unsaved edit', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        l.recordEdit_editCardTooltip(l.settings_conflict_ref_species),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('species_header_common_name')),
      'Big Shark',
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('entity-search-action-species')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(EntitySearchHeader),
        matching: find.byType(TextField),
      ),
      'zzz',
    );
    // Every frame of the search, not only the settled one, keeps the pane.
    for (var i = 0; i < 6; i++) {
      await tester.pump(kEntitySearchDebounce ~/ 2);
      expect(find.byType(SpeciesDetailPage), findsOneWidget);
    }
    await tester.pumpAndSettle();

    expect(find.byType(SpeciesDetailPage), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SpeciesDetailPage),
        matching: find.text('Big Shark'),
      ),
      findsWidgets,
    );
  });

  testWidgets('a pushed Species keeps its back arrow after a summary tap', (
    tester,
  ) async {
    await _pump(tester, pushed: true);

    await tester.tap(
      find.descendant(
        of: find.byType(LifeListSummaryPane),
        matching: _plate('Green Sea Turtle'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SpeciesDetailPage), findsOneWidget);
    expect(_router.canPop(), isTrue);
  });

  testWidgets('a pushed Species keeps its back arrow after a delete', (
    tester,
  ) async {
    await _pump(tester, pushed: true);
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_detail_menu')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesManage_deleteButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesManage_deleteButton).last);
    await tester.pumpAndSettle();

    expect(find.byType(LifeListSummaryPane), findsOneWidget);
    expect(_router.canPop(), isTrue);
  });

  Future<void> openAndEdit(WidgetTester tester) async {
    await tester.tap(_inMaster(_plate('Whale Shark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        l.recordEdit_editCardTooltip(l.settings_conflict_ref_species),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('species_header_common_name')),
      'Big Shark',
    );
    await tester.pumpAndSettle();
  }

  Finder typedName() => find.descendant(
    of: find.byType(SpeciesDetailPage),
    matching: find.text('Big Shark'),
  );

  testWidgets('narrowing mid-edit keeps the species and its unsaved edit', (
    tester,
  ) async {
    await _pump(tester);
    await openAndEdit(tester);

    tester.view.physicalSize = const Size(700, 900);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(MasterDetailScaffold), findsNothing);
    expect(find.byType(SpeciesDetailPage), findsOneWidget);
    expect(typedName(), findsWidgets);
    expect(find.byType(LifeListLine), findsNothing);

    // Wide again, it goes back into the pane, still being edited.
    tester.view.physicalSize = const Size(1400, 900);
    await tester.pumpAndSettle();
    expect(find.byType(MasterDetailScaffold), findsOneWidget);
    expect(typedName(), findsWidgets);
  });

  testWidgets('back from the kept species asks about the unsaved edit', (
    tester,
  ) async {
    await _pump(tester);
    await openAndEdit(tester);
    tester.view.physicalSize = const Size(700, 900);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(l.common_action_back));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(_location(), '/species?selected=shark');
  });

  testWidgets('after Cancel, back from the kept species shows the list', (
    tester,
  ) async {
    await _pump(tester);
    await openAndEdit(tester);
    tester.view.physicalSize = const Size(700, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.common_action_cancel).first);
    await tester.pumpAndSettle();
    // Cancel with changes asks to discard them.
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(l.forms_discard_discard),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    // The species stays in view once its edit has ended.
    expect(find.byType(SpeciesDetailPage), findsOneWidget);

    await tester.tap(find.byTooltip(l.common_action_back));
    await tester.pumpAndSettle();

    expect(_location(), '/species');
    expect(find.byType(SpeciesDetailPage), findsNothing);
    expect(find.byType(LifeListLine), findsOneWidget);
  });
}
