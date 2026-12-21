import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/reef/domain/entities/nearby_species.dart';
import 'package:submersion/features/species_id/data/services/species_review_saver.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/pages/species_review_page.dart';
import 'package:submersion/features/species_id/presentation/providers/recorded_nearby_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_answer_menu.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';

import '../../media/presentation/support/media_widget_harness.dart';
import '../data/identification_fixtures.dart';

/// Records what Save was given, writing nothing.
class _Saver implements SpeciesReviewSaver {
  final saved = <SpeciesReviewEdits>[];
  Object? failure;

  /// While set, a save waits for it, as a long one does.
  Completer<void>? hold;

  @override
  Future<void> save(SpeciesReviewEdits edits, List<ReviewGroup> groups) async {
    if (failure != null) throw failure!;
    saved.add(edits);
    await hold?.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Species to review: decisions held until Save (issue #4727).
void main() {
  const scope = DiveReviewScope('d1');
  late _Saver saver;

  final tagged = ReviewItem(
    media: testMediaItem(id: 'a', diveId: 'd1'),
    tag: MediaSpeciesTag(
      id: 't1',
      mediaId: 'a',
      speciesId: 'sp1',
      createdAt: DateTime.utc(2026),
      unconfirmed: true,
    ),
  );
  final tagRow = ReviewRow(
    key: 's:sp1',
    species: const Species(
      id: 'sp1',
      commonName: 'Rock Beauty',
      category: SpeciesCategory.fish,
    ),
    items: [tagged],
  );
  final suggestion = groupSuggestions([identification('i1')], const []).single;
  final suggestedRow = ReviewRow(
    key: 'g:1',
    candidate: suggestion.top.candidate,
    items: [
      ReviewItem(
        media: testMediaItem(id: 'b', diveId: 'd1'),
        suggestion: suggestion,
        score: 0.71,
      ),
    ],
  );

  /// The "Recorded nearby" list each row is asked about, by request.
  late List<NearbyListRequest> nearbyAsked;

  /// Pumps the page; the "Recorded nearby" list is [nearby], so no test
  /// here reaches GBIF.
  Future<void> pump(
    WidgetTester tester, {
    required List<ReviewRow> taggedRows,
    List<ReviewRow> suggestedRows = const [],
    NearbySpecies? nearby,
    Completer<NearbySpecies?>? pending,
    Locale locale = const Locale('en'),
    bool viaRoute = false,
  }) async {
    saver = _Saver();
    nearbyAsked = [];
    await tester.pumpWidget(
      await mediaTestApp(
        locale: locale,
        overrides: [
          speciesReviewProvider(scope).overrideWith(
            (ref) async => [
              // The repository makes no group for media with nothing.
              if (taggedRows.isNotEmpty || suggestedRows.isNotEmpty)
                ReviewGroup(
                  kind: ReviewGroupKind.dive,
                  diveId: 'd1',
                  diveNumber: 42,
                  diveName: 'Punta Sur',
                  tagged: taggedRows,
                  suggested: suggestedRows,
                ),
            ],
          ),
          speciesReviewSaverProvider.overrideWithValue(saver),
          recordedNearbyListProvider.overrideWith((ref, request) {
            nearbyAsked.add(request);
            return pending?.future ?? Future.value(nearby);
          }),
        ],
        home: viaRoute
            ? Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SpeciesReviewPage(scope: scope),
                    ),
                  ),
                  child: const Text('launch'),
                ),
              )
            : const SpeciesReviewPage(scope: scope),
      ),
    );
    await tester.pumpAndSettle();
    if (viaRoute) {
      await tester.tap(find.text('launch'));
      await tester.pumpAndSettle();
    }
  }

  Finder save() => find.byKey(const ValueKey('species_review_save'));

  group('Recorded nearby (issue #4668)', () {
    Finder markerIn(String rowKey) => find.descendant(
      of: find.byKey(ValueKey(rowKey)),
      matching: find.text('Recorded nearby'),
    );
    const taggedRowKey = 'species_review_row_s:sp1_a';
    const suggestedRowKey = 'species_review_row_g:1_b';
    // The suggested row's candidate, by its GBIF key alone.
    const keyOnly = NearbySpecies(speciesKeys: {2393681});

    testWidgets('a suggested row recorded nearby says so', (tester) async {
      await pump(
        tester,
        taggedRows: [tagRow],
        suggestedRows: [suggestedRow],
        nearby: keyOnly,
      );
      expect(markerIn(suggestedRowKey), findsOneWidget);
      expect(markerIn(taggedRowKey), findsNothing);
      // The dive's list: a review row passes no photo position.
      expect(nearbyAsked.toSet(), {(diveId: 'd1', photo: null, siteId: null)});
    });

    testWidgets('a tagged row of a catalogue species on the list says so', (
      tester,
    ) async {
      await pump(
        tester,
        taggedRows: [tagRow],
        nearby: const NearbySpecies(
          matched: [MatchedNearbySpecies(speciesId: 'sp1', occurrenceCount: 3)],
        ),
      );
      expect(markerIn(taggedRowKey), findsOneWidget);
    });

    testWidgets('an app tag of a species outside the catalogue says so, by '
        'the key it was tagged from', (tester) async {
      final ownRow = ReviewRow(
        key: 's:own-9',
        species: const Species(
          id: 'own-9',
          commonName: 'Spotted Drum',
          category: SpeciesCategory.fish,
        ),
        items: [
          ReviewItem(
            media: testMediaItem(id: 'a', diveId: 'd1'),
            tag: MediaSpeciesTag(
              id: 't9',
              mediaId: 'a',
              speciesId: 'own-9',
              createdAt: DateTime.utc(2026),
              unconfirmed: true,
            ),
            tagGbifKey: 2401398,
          ),
        ],
      );
      await pump(
        tester,
        taggedRows: [ownRow],
        nearby: const NearbySpecies(speciesKeys: {2401398}),
      );
      expect(markerIn('species_review_row_s:own-9_a'), findsOneWidget);
    });

    testWidgets('a row of photos in no dive reads its photo\'s own position', (
      tester,
    ) async {
      saver = _Saver();
      nearbyAsked = [];
      final unfiled = ReviewRow(
        key: 'g:1',
        candidate: suggestedRow.candidate,
        items: [
          ReviewItem(
            media: testMediaItem(
              id: 'e',
            ).copyWith(latitude: 12.2, longitude: -68.3),
            suggestion: suggestion,
            score: 0.71,
          ),
        ],
      );
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            speciesReviewProvider(scope).overrideWith(
              (ref) async => [
                ReviewGroup(
                  kind: ReviewGroupKind.otherPhotos,
                  tagged: const [],
                  suggested: [unfiled],
                ),
              ],
            ),
            speciesReviewSaverProvider.overrideWithValue(saver),
            recordedNearbyListProvider.overrideWith((ref, request) {
              nearbyAsked.add(request);
              return Future.value(keyOnly);
            }),
          ],
          home: const SpeciesReviewPage(scope: scope),
        ),
      );
      await tester.pumpAndSettle();

      expect(nearbyAsked.toSet(), {
        (diveId: null, photo: const GeoPoint(12.2, -68.3), siteId: null),
      });
      expect(markerIn('species_review_row_g:1_e'), findsOneWidget);
    });

    testWidgets('a row of the app\'s tags says so by its tag\'s key, though '
        'a suggestion with another key is grouped under it', (tester) async {
      // The suggestion matched the tagged species by name, under a synonym's
      // key; the tag was made from the key the nearby list holds.
      final ownRow = ReviewRow(
        key: 's:own-9',
        species: const Species(
          id: 'own-9',
          commonName: 'Spotted Drum',
          category: SpeciesCategory.fish,
        ),
        items: [
          ReviewItem(
            media: testMediaItem(id: 'a', diveId: 'd1'),
            tag: MediaSpeciesTag(
              id: 't9',
              mediaId: 'a',
              speciesId: 'own-9',
              createdAt: DateTime.utc(2026),
              unconfirmed: true,
            ),
            tagGbifKey: 2401398,
          ),
          ReviewItem(
            media: testMediaItem(id: 'b', diveId: 'd1'),
            suggestion: suggestion,
            score: 0.71,
          ),
        ],
      );
      await pump(
        tester,
        taggedRows: [ownRow],
        nearby: const NearbySpecies(speciesKeys: {2401398}),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('species_review_row_s:own-9_b')),
          matching: find.text('Recorded nearby'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the marker is read with the row', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        taggedRows: [tagRow],
        suggestedRows: [suggestedRow],
        nearby: keyOnly,
      );
      // One label holds the species, its counts and the marker: a screen
      // reader says them together, not as a stray line of its own.
      expect(
        find.bySemanticsLabel(
          RegExp(r'Queen Parrotfish[\s\S]*on 1 photo[\s\S]*Recorded nearby'),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Recorded nearby'), findsNothing);
      semantics.dispose();
    });

    testWidgets('the marker adds no colour to the row\'s secondary line', (
      tester,
    ) async {
      await pump(
        tester,
        taggedRows: const [],
        suggestedRows: [suggestedRow],
        nearby: keyOnly,
      );
      Color? colourOf(Finder text) =>
          tester.renderObject<RenderParagraph>(text).text.style?.color;
      expect(
        colourOf(find.text('Recorded nearby')),
        colourOf(find.textContaining('on 1 photo')),
      );
    });

    testWidgets('while the list loads, no row shows the marker', (
      tester,
    ) async {
      await pump(
        tester,
        taggedRows: [tagRow],
        suggestedRows: [suggestedRow],
        pending: Completer<NearbySpecies?>(),
      );
      expect(find.text('Rock Beauty'), findsOneWidget);
      expect(find.text('Recorded nearby'), findsNothing);
    });

    testWidgets('with no list, no row shows the marker', (tester) async {
      await pump(tester, taggedRows: [tagRow], suggestedRows: [suggestedRow]);
      expect(find.text('Rock Beauty'), findsOneWidget);
      expect(find.text('Recorded nearby'), findsNothing);
    });

    testWidgets('a row says it once, not on each photo', (tester) async {
      final twoPhotos = ReviewRow(
        key: 'g:1',
        candidate: suggestedRow.candidate,
        items: [
          ...suggestedRow.items,
          ReviewItem(
            media: testMediaItem(id: 'c', diveId: 'd1'),
            suggestion: suggestion,
            score: 0.64,
          ),
        ],
      );
      await pump(
        tester,
        taggedRows: const [],
        suggestedRows: [twoPhotos],
        nearby: keyOnly,
      );
      expect(find.text('Recorded nearby'), findsOneWidget);
    });

    testWidgets('neither a row nor its photos show a score: a model score is '
        'not how often a name is right (issue #5121)', (tester) async {
      final twoPhotos = ReviewRow(
        key: 'g:1',
        candidate: suggestedRow.candidate,
        items: [
          ...suggestedRow.items,
          ReviewItem(
            media: testMediaItem(id: 'c', diveId: 'd1'),
            suggestion: suggestion,
            score: 0.64,
          ),
        ],
      );
      await pump(tester, taggedRows: const [], suggestedRows: [twoPhotos]);
      expect(find.textContaining('%'), findsNothing);
      await tester.tap(find.text('Queen Parrotfish'));
      await tester.pumpAndSettle();
      expect(find.textContaining('%'), findsNothing);
    });
  });

  group('a card on a phone and on a desktop (issues #5127 and #5996)', () {
    Future<void> at(WidgetTester tester, double width) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.reset);
      await pump(tester, taggedRows: [tagRow]);
    }

    final name = find.text('Rock Beauty');
    final keep = find.byKey(const ValueKey('species_review_keep_s:sp1'));

    testWidgets('on a phone its answers go under the name, which keeps one '
        'line', (tester) async {
      await at(tester, 400);

      expect(
        tester.getTopLeft(keep).dy,
        greaterThan(tester.getBottomLeft(name).dy),
      );
      // The name keeps one line.
      expect(tester.getSize(name).height, lessThan(30));
    });

    testWidgets('on a desktop the cards keep to a column in the middle', (
      tester,
    ) async {
      await at(tester, 1000);

      final card = find.byKey(const ValueKey('species_review_row_s:sp1_a'));
      final rect = tester.getRect(card);
      expect(rect.width, lessThanOrEqualTo(kReviewMaxWidth));
      expect(rect.left, closeTo(1000 - rect.right, 1));
      expect(
        tester.getTopLeft(keep).dy,
        greaterThan(tester.getBottomLeft(name).dy),
      );
    });
  });

  // Issue #656: the app's tags arrive ordered by their stored English names;
  // the rows follow the names they show.
  testWidgets('tagged rows read in the order of their shown names', (
    tester,
  ) async {
    ReviewRow shark(String id, String name) => ReviewRow(
      key: 's:$id',
      species: Species(
        id: id,
        commonName: name,
        category: SpeciesCategory.shark,
        isBuiltIn: true,
      ),
      items: [tagged],
    );
    await pump(
      tester,
      locale: const Locale('de'),
      taggedRows: [
        shark('sp_great_white_shark', 'Great White Shark'),
        shark('sp_whale_shark', 'Whale Shark'),
      ],
    );

    expect(
      tester.getTopLeft(find.text('Walhai')).dy,
      lessThan(tester.getTopLeft(find.text('Weißer Hai')).dy),
    );
  });

  testWidgets('tags and suggestions as cards, the dive in the title and how '
      'many are answered under it (issue #5996)', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggestedRows: [suggestedRow]);

    expect(find.text('Dive 42, Punta Sur'), findsOneWidget);
    expect(find.text('The app tagged this'), findsOneWidget);
    expect(find.text('The app suggests this'), findsOneWidget);
    expect(find.text('Rock Beauty'), findsOneWidget);
    expect(find.textContaining('on 1 photo'), findsWidgets);
    expect(find.text('Answered 0 of 2'), findsOneWidget);
    // One dive's review is that dive: no heading over its cards.
    expect(find.byKey(const ValueKey('species_review_dive_d1')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();
    expect(find.text('Answered 1 of 2'), findsOneWidget);
  });

  testWidgets('Yes is held until Save', (tester) async {
    await pump(tester, taggedRows: [tagRow]);
    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();

    expect(find.text('Tagged'), findsOneWidget);
    expect(saver.saved, isEmpty);

    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(
      saver.saved.single.decisionFor('s:sp1', 'a'),
      ReviewDecision.confirm,
    );
  });

  testWidgets('Cancel with a decision asks first', (tester) async {
    await pump(tester, taggedRows: [tagRow]);
    await tester.tap(find.byKey(const ValueKey('species_review_drop_s:sp1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('species_review_cancel')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('Cancel, then Discard, leaves the page and saves nothing', (
    tester,
  ) async {
    await pump(tester, taggedRows: [tagRow], viaRoute: true);
    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_review_cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(SpeciesReviewPage), findsNothing);
    expect(find.text('launch'), findsOne);
    expect(saver.saved, isEmpty);
  });

  testWidgets('switching section or quitting asks first while answers are '
      'held', (tester) async {
    await pump(tester, taggedRows: [tagRow]);
    final guard = ProviderScope.containerOf(
      tester.element(find.byType(SpeciesReviewPage)),
    ).read(appExitGuardProvider);
    // Nothing held: nothing to ask.
    expect(await guard.mayLeave(), isTrue);

    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();
    var left = false;
    unawaited(guard.mayLeave().then((ok) => left = ok));
    await tester.pumpAndSettle();
    expect(find.text('Discard'), findsOne);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(left, isTrue);
    expect(saver.saved, isEmpty);
  });

  testWidgets('a row\'s Undo takes back its answer', (tester) async {
    await pump(tester, taggedRows: [tagRow]);
    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_review_undo_s:sp1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('species_review_keep_s:sp1')), findsOne);
    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);
  });

  testWidgets('tags only, with no Suggested section, where identification '
      'does not run', (tester) async {
    await pump(tester, taggedRows: [tagRow]);
    expect(find.text('The app thinks these might be'), findsNothing);
    expect(find.text('Rock Beauty'), findsOneWidget);
  });

  testWidgets('with large text the progress line takes the room it needs, '
      'not the title\'s (issue #5996)', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, taggedRows: [tagRow]);

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(NavigationToolbar)).height,
      kToolbarHeight,
    );
    expect(find.text('Answered 0 of 1'), findsOneWidget);
  });

  testWidgets('nothing to review', (tester) async {
    await pump(tester, taggedRows: const []);
    expect(find.text('Nothing to review'), findsOneWidget);
  });

  Finder crop(String row, String media) =>
      find.byKey(ValueKey('species_review_crop_${row}_$media'));
  Finder preview(String name) =>
      find.byKey(ValueKey('species_review_preview_$name'));

  /// Leaves the preview as Back does, whichever way it opened.
  Future<void> closePreview(WidgetTester tester) async {
    Navigator.of(tester.element(preview('position'))).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('a row answered differently per photo says on how many', (
    tester,
  ) async {
    final mixed = ReviewRow(
      key: 's:sp1',
      species: tagRow.species,
      items: [tagged, ...suggestedRow.items],
    );
    await pump(tester, taggedRows: [mixed]);
    await tester.tap(crop('s:sp1', 'a'));
    await tester.pumpAndSettle();
    await tester.tap(preview('yes'));
    await closePreview(tester);
    await tester.tap(crop('s:sp1', 'b'));
    await tester.pumpAndSettle();
    await tester.tap(preview('no'));
    await closePreview(tester);
    expect(find.text('Tagged on 1 of 2'), findsOneWidget);
  });

  testWidgets('opening a photo with a decision held asks nothing and keeps '
      'it', (tester) async {
    await pump(tester, taggedRows: [tagRow]);
    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();
    await tester.tap(crop('s:sp1', 'a'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Tagged'), findsWidgets);
    await closePreview(tester);
    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(
      saver.saved.single.decisionFor('s:sp1', 'a'),
      ReviewDecision.confirm,
    );
  });

  testWidgets('a decision made in the preview reaches Save', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggestedRows: [suggestedRow]);
    await tester.tap(crop('g:1', 'b'));
    await tester.pumpAndSettle();
    await tester.tap(preview('yes'));
    await closePreview(tester);
    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNotNull);
    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(saver.saved.single.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(saver.saved.single.decisionFor('s:sp1', 'a'), isNull);
  });

  testWidgets('a row named another species from its possible matches '
      'reads it and reaches Save (issue #5854)', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggestedRows: [suggestedRow]);

    final another = find.byKey(const ValueKey('species_review_another_g:1'));
    await tester.ensureVisible(another);
    await tester.pumpAndSettle();
    await tester.tap(another);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_review_match_5')));
    await tester.pumpAndSettle();

    expect(find.text('Tagged as Stoplight Parrotfish'), findsOne);
    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNotNull);
    await tester.tap(save());
    await tester.pumpAndSettle();
    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.another);
    expect(edits.namedFor('g:1', 'b')!.candidate!.gbifKey, 5);
    expect(edits.decisionFor('s:sp1', 'a'), isNull);
  });

  testWidgets('a tagged row with no matches on this device offers the '
      'search alone', (tester) async {
    await pump(tester, taggedRows: [tagRow]);

    await tester.tap(
      find.byKey(const ValueKey('species_review_another_s:sp1')),
    );
    await tester.pumpAndSettle();

    expect(find.text('What is it?'), findsOne);
    expect(find.text('Possible matches'), findsNothing);
    expect(find.byKey(const ValueKey('species_review_search_all')), findsOne);
  });

  testWidgets('a save that fails says so and keeps the decisions', (
    tester,
  ) async {
    await pump(tester, taggedRows: [tagRow]);
    saver.failure = StateError('database closed');
    await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
    await tester.pumpAndSettle();
    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(find.text("Couldn't save. Try again."), findsOneWidget);
    expect(find.text('Tagged'), findsOneWidget);
  });

  group('while and after a save (issue #5996)', () {
    /// The page over a review whose first read lists [tagRow] and
    /// [suggestedRow] and whose later reads wait for [reload].
    Future<void> pumpReloading(
      WidgetTester tester,
      Completer<List<ReviewGroup>> reload,
    ) async {
      saver = _Saver();
      var reads = 0;
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            speciesReviewProvider(scope).overrideWith((ref) async {
              if (reads++ > 0) return reload.future;
              return [
                ReviewGroup(
                  kind: ReviewGroupKind.dive,
                  diveId: 'd1',
                  tagged: [tagRow],
                  suggested: [suggestedRow],
                ),
              ];
            }),
            speciesReviewSaverProvider.overrideWithValue(saver),
            recordedNearbyListProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          home: const SpeciesReviewPage(scope: scope),
        ),
      );
      await tester.pumpAndSettle();
    }

    final keepTag = find.byKey(const ValueKey('species_review_keep_s:sp1'));
    final keepSuggestion = find.byKey(
      const ValueKey('species_review_keep_g:1'),
    );

    testWidgets('the answers stay on their cards until the review has read '
        'what was saved', (tester) async {
      final reload = Completer<List<ReviewGroup>>();
      await pumpReloading(tester, reload);
      await tester.tap(keepTag);
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pump();
      await tester.pump();

      // Saved, the review not read again yet: still answered.
      expect(saver.saved, hasLength(1));
      expect(find.text('Tagged'), findsOneWidget);
      expect(find.text('Answered 1 of 2'), findsOneWidget);

      reload.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('Nothing to review'), findsOneWidget);
      expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);
    });

    testWidgets('a review that cannot be read again after a save still '
        'clears what was saved', (tester) async {
      final reload = Completer<List<ReviewGroup>>();
      await pumpReloading(tester, reload);
      await tester.tap(keepTag);
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pump();

      reload.completeError(StateError('no logbook'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save. Try again."), findsNothing);
      expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);
    });

    testWidgets('nothing can be answered while a save runs, so no answer is '
        'lost to it', (tester) async {
      final reload = Completer<List<ReviewGroup>>();
      await pumpReloading(tester, reload);
      final hold = saver.hold = Completer<void>();
      await tester.tap(keepTag);
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pump();

      expect(
        find.byKey(const ValueKey('species_review_answer_menu')),
        findsOneWidget,
      );
      expect(find.byType(PopupMenuButton<ReviewAnswerAll>), findsNothing);
      await tester.tap(keepSuggestion, warnIfMissed: false);
      await tester.pump();
      expect(find.text('Answered 1 of 2'), findsOneWidget);

      // Nor from the keyboard: the card's buttons take no focus, and one
      // activated anyway (Enter on a button focused before Save) does
      // nothing.
      final button = find.descendant(
        of: keepSuggestion,
        matching: find.byType(Focus),
      );
      expect(Focus.of(tester.element(button.first)).canRequestFocus, isFalse);
      tester.widget<FilledButton>(keepSuggestion).onPressed!();
      await tester.pump();
      expect(find.text('Answered 1 of 2'), findsOneWidget);

      hold.complete();
      reload.complete(const []);
      await tester.pumpAndSettle();
      expect(saver.saved.single.decisionFor('g:1', 'b'), isNull);
    });
  });

  testWidgets('an answer chosen from a menu opened before a reload stages '
      'nothing for rows the reload took away (issue #5996)', (tester) async {
    saver = _Saver();
    var suggested = [suggestedRow];
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesReviewProvider(scope).overrideWith(
            (ref) async => [
              ReviewGroup(
                kind: ReviewGroupKind.dive,
                diveId: 'd1',
                tagged: [tagRow],
                suggested: suggested,
              ),
            ],
          ),
          speciesReviewSaverProvider.overrideWithValue(saver),
          recordedNearbyListProvider.overrideWith((ref, request) async => null),
        ],
        home: const SpeciesReviewPage(scope: scope),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_review_answer_menu')));
    await tester.pumpAndSettle();

    // A sync settles the dive's suggestions while the menu is open.
    suggested = const [];
    ProviderScope.containerOf(
      tester.element(find.byType(SpeciesReviewPage)),
    ).invalidate(speciesReviewProvider(scope));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('species_review_add_all_d1')));
    await tester.pumpAndSettle();

    expect(find.text('Answered 0 of 1'), findsOneWidget);
    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);
  });

  testWidgets('a decision whose row a reload replaced is dropped: nothing '
      'is left to save', (tester) async {
    saver = _Saver();
    var rows = (tagged: const <ReviewRow>[], suggested: [suggestedRow]);
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesReviewProvider(scope).overrideWith(
            (ref) async => [
              ReviewGroup(
                kind: ReviewGroupKind.dive,
                diveId: 'd1',
                tagged: rows.tagged,
                suggested: rows.suggested,
              ),
            ],
          ),
          speciesReviewSaverProvider.overrideWithValue(saver),
          // No list: nothing here reaches GBIF or a logbook.
          recordedNearbyListProvider.overrideWith((ref, request) async => null),
        ],
        home: const SpeciesReviewPage(scope: scope),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('species_review_drop_g:1')));
    await tester.pumpAndSettle();
    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNotNull);

    // A run applies the suggested species to photo b meanwhile: b is now
    // the app's tag, in the species' own row, to decide afresh.
    rows = (
      tagged: [
        ReviewRow(
          key: 's:sp1',
          species: tagRow.species,
          items: [
            ReviewItem(
              media: suggestedRow.items.single.media,
              tag: MediaSpeciesTag(
                id: 't2',
                mediaId: 'b',
                speciesId: 'sp1',
                createdAt: DateTime.utc(2026),
                unconfirmed: true,
              ),
            ),
          ],
        ),
      ],
      suggested: const <ReviewRow>[],
    );
    ProviderScope.containerOf(
      tester.element(find.byType(SpeciesReviewPage)),
    ).invalidate(speciesReviewProvider(scope));
    await tester.pumpAndSettle();

    expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);
  });

  testWidgets('a dive with no number and no name is headed as the dive '
      'pages head it', (tester) async {
    saver = _Saver();
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesReviewProvider(scope).overrideWith(
            (ref) async => [
              ReviewGroup(
                kind: ReviewGroupKind.dive,
                diveId: 'd1',
                tagged: [tagRow],
                suggested: const [],
              ),
            ],
          ),
          speciesReviewSaverProvider.overrideWithValue(saver),
          // No list: nothing here reaches GBIF or a logbook.
          recordedNearbyListProvider.overrideWith((ref, request) async => null),
        ],
        home: const SpeciesReviewPage(scope: scope),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unknown Site'), findsOneWidget);
  });

  testWidgets('a review that cannot be read says so, not that there is '
      'nothing', (tester) async {
    saver = _Saver();
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesReviewProvider(
            scope,
          ).overrideWith((ref) async => throw StateError('no logbook')),
          speciesReviewSaverProvider.overrideWithValue(saver),
          // No list: nothing here reaches GBIF or a logbook.
          recordedNearbyListProvider.overrideWith((ref, request) async => null),
        ],
        home: const SpeciesReviewPage(scope: scope),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Nothing to review'), findsNothing);
  });

  group('answering a dive or every dive at once (issues #5127, #5996)', () {
    ReviewRow tagRowOf(String diveId, String speciesId, String mediaId) =>
        ReviewRow(
          key: 's:$speciesId',
          species: Species(
            id: speciesId,
            commonName: 'Fish $speciesId',
            category: SpeciesCategory.fish,
          ),
          items: [
            ReviewItem(
              media: testMediaItem(id: mediaId, diveId: diveId),
              tag: MediaSpeciesTag(
                id: 't-$mediaId',
                mediaId: mediaId,
                speciesId: speciesId,
                createdAt: DateTime.utc(2026),
                unconfirmed: true,
              ),
            ),
          ],
        );

    Future<void> pumpLog(WidgetTester tester, List<ReviewGroup> groups) async {
      saver = _Saver();
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            speciesReviewProvider(
              const LogReviewScope(),
            ).overrideWith((ref) async => groups),
            speciesReviewSaverProvider.overrideWithValue(saver),
            recordedNearbyListProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          home: const SpeciesReviewPage(scope: LogReviewScope()),
        ),
      );
      await tester.pumpAndSettle();
    }

    final d1 = ReviewGroup(
      kind: ReviewGroupKind.dive,
      diveId: 'd1',
      diveNumber: 1,
      tagged: [tagRowOf('d1', 'sp1', 'a'), tagRowOf('d1', 'sp2', 'b')],
      suggested: const [],
    );
    final d2 = ReviewGroup(
      kind: ReviewGroupKind.dive,
      diveId: 'd2',
      diveNumber: 2,
      tagged: [tagRowOf('d2', 'sp3', 'c')],
      suggested: const [],
    );

    final appBarMenu = find.byKey(const ValueKey('species_review_answer_menu'));

    testWidgets('a dive\'s menu opened before a photo moved to another dive '
        'answers nothing on that other dive', (tester) async {
      saver = _Saver();
      ReviewRow suggestionOn(String diveId) => ReviewRow(
        key: suggestedRow.key,
        candidate: suggestedRow.candidate,
        items: [
          ReviewItem(
            media: testMediaItem(id: 'b', diveId: diveId),
            suggestion: suggestedRow.items.single.suggestion,
            score: 0.71,
          ),
        ],
      );
      var moved = false;
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            speciesReviewProvider(const LogReviewScope()).overrideWith(
              (ref) async => [
                ReviewGroup(
                  kind: ReviewGroupKind.dive,
                  diveId: 'd1',
                  diveNumber: 1,
                  tagged: [tagRowOf('d1', 'sp1', 'a')],
                  suggested: moved ? const [] : [suggestionOn('d1')],
                ),
                ReviewGroup(
                  kind: ReviewGroupKind.dive,
                  diveId: 'd2',
                  diveNumber: 2,
                  tagged: [tagRowOf('d2', 'sp2', 'c')],
                  suggested: moved ? [suggestionOn('d2')] : const [],
                ),
              ],
            ),
            speciesReviewSaverProvider.overrideWithValue(saver),
            recordedNearbyListProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          home: const SpeciesReviewPage(scope: LogReviewScope()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('species_review_dive_d1')),
          matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
        ),
      );
      await tester.pumpAndSettle();

      // A sync moves photo b, with its suggestion, to dive 2 meanwhile.
      moved = true;
      ProviderScope.containerOf(
        tester.element(find.byType(SpeciesReviewPage)),
      ).invalidate(speciesReviewProvider(const LogReviewScope()));
      await tester.pump();
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('species_review_dismiss_all_d1')),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<AppBarTextAction>(save()).onPressed, isNull);
      expect(find.text('Answered 0 of 3'), findsOneWidget);
    });

    Future<void> choose(WidgetTester tester, Finder menu, String key) async {
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    testWidgets('one dive\'s Yes to all its tags is in the app bar, and '
        'nothing there answers every dive', (tester) async {
      await pump(tester, taggedRows: [tagRow]);

      await tester.tap(appBarMenu);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('species_review_confirm_all_d1')),
        findsOneWidget,
      );
      expect(find.text('Yes to all the app\'s tags'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('species_review_confirm_all_dives')),
        findsNothing,
      );
    });

    testWidgets('on the log, a dive\'s menu answers that dive\'s tags only', (
      tester,
    ) async {
      await pumpLog(tester, [d1, d2]);

      await choose(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('species_review_dive_d1')),
          matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
        ),
        'species_review_confirm_all_d1',
      );
      await tester.tap(save());
      await tester.pumpAndSettle();

      final edits = saver.saved.single;
      expect(edits.decisionFor('s:sp1', 'a'), ReviewDecision.confirm);
      expect(edits.decisionFor('s:sp2', 'b'), ReviewDecision.confirm);
      expect(edits.decisionFor('s:sp3', 'c'), isNull);
    });

    testWidgets('each dive is headed, with how many of its species are '
        'answered', (tester) async {
      await pumpLog(tester, [d1, d2]);

      for (final (dive, line) in [
        ('d1', 'Answered 0 of 2'),
        ('d2', 'Answered 0 of 1'),
      ]) {
        await tester.scrollUntilVisible(
          find.byKey(ValueKey('species_review_dive_$dive')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.descendant(
            of: find.byKey(ValueKey('species_review_dive_$dive')),
            matching: find.text(line),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('Answered 0 of 3'), findsOneWidget);
    });

    testWidgets('over several dives, the app bar confirms them all, then has '
        'nothing left to offer', (tester) async {
      await pumpLog(tester, [d1, d2]);

      await choose(tester, appBarMenu, 'species_review_confirm_all_dives');

      // Every tag decided: no menu is left anywhere.
      expect(find.byType(PopupMenuButton<ReviewAnswerAll>), findsNothing);
      expect(find.text('Answered 3 of 3'), findsOneWidget);
      await tester.tap(save());
      await tester.pumpAndSettle();
      final edits = saver.saved.single;
      expect(edits.decisionFor('s:sp1', 'a'), ReviewDecision.confirm);
      expect(edits.decisionFor('s:sp3', 'c'), ReviewDecision.confirm);
    });

    testWidgets('nothing for every dive when only one dive has tags', (
      tester,
    ) async {
      await pumpLog(tester, [
        d1,
        ReviewGroup(
          kind: ReviewGroupKind.dive,
          diveId: 'd2',
          diveNumber: 2,
          tagged: const [],
          suggested: [suggestedRow],
        ),
      ]);

      expect(
        find.descendant(
          of: appBarMenu,
          matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
        ),
        findsNothing,
      );
    });

    testWidgets('a log of many dives and species lays out on a phone and '
        'scrolls to the last card', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 700);
      addTearDown(tester.view.reset);
      await pumpLog(tester, [
        for (var dive = 0; dive < 12; dive++)
          ReviewGroup(
            kind: ReviewGroupKind.dive,
            diveId: 'dv$dive',
            diveNumber: 1000 + dive,
            diveName: 'A dive site with a long name, $dive',
            tagged: [
              for (var sp = 0; sp < 5; sp++)
                tagRowOf('dv$dive', 'sp${dive}_$sp', 'm${dive}_$sp'),
            ],
            suggested: const [],
          ),
      ]);
      expect(tester.takeException(), isNull);
      expect(find.text('Answered 0 of 60'), findsOneWidget);

      final last = find.byKey(const ValueKey('species_review_keep_s:sp11_4'));
      await tester.scrollUntilVisible(
        last,
        600,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.text('Answered 1 of 60'), findsOneWidget);
    });
  });
}
