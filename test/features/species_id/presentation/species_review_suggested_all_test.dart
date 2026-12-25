import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/species_review_saver.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/pages/species_review_page.dart';
import 'package:submersion/features/species_id/presentation/providers/recorded_nearby_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_answer_menu.dart';

import '../../media/presentation/support/media_widget_harness.dart';
import '../data/identification_fixtures.dart';

/// Records what Save was given, writing nothing.
class _Saver implements SpeciesReviewSaver {
  final saved = <SpeciesReviewEdits>[];

  @override
  Future<void> save(SpeciesReviewEdits edits, List<ReviewGroup> groups) async {
    saved.add(edits);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answering many species at once (issues #5762 and #5996): a dive's
/// tags or suggestions from the menu on its heading, or in the app bar on
/// one dive's review, and every dive's from the app bar on the log.
void main() {
  const scope = DiveReviewScope('d1');
  late _Saver saver;

  final tagRow = ReviewRow(
    key: 's:sp1',
    species: const Species(
      id: 'sp1',
      commonName: 'Rock Beauty',
      category: SpeciesCategory.fish,
    ),
    items: [
      ReviewItem(
        media: testMediaItem(id: 'a', diveId: 'd1'),
        tag: MediaSpeciesTag(
          id: 't1',
          mediaId: 'a',
          speciesId: 'sp1',
          createdAt: DateTime.utc(2026),
          unconfirmed: true,
        ),
      ),
    ],
  );
  final suggestion = groupSuggestions([identification('i1')], const []).single;
  ReviewRow suggestedRow(String key, String mediaId) => ReviewRow(
    key: key,
    candidate: suggestion.top.candidate,
    items: [
      ReviewItem(
        media: testMediaItem(id: mediaId, diveId: 'd1'),
        suggestion: suggestion,
        score: 0.71,
      ),
    ],
  );
  final suggestedRows = [suggestedRow('g:1', 'b'), suggestedRow('g:2', 'c')];

  Future<void> pump(
    WidgetTester tester, {
    List<ReviewRow> taggedRows = const [],
    required List<ReviewRow> suggested,
    Locale locale = const Locale('en'),
  }) async {
    saver = _Saver();
    await tester.pumpWidget(
      await mediaTestApp(
        locale: locale,
        overrides: [
          speciesReviewProvider(scope).overrideWith(
            (ref) async => [
              ReviewGroup(
                kind: ReviewGroupKind.dive,
                diveId: 'd1',
                diveNumber: 42,
                diveName: 'Punta Sur',
                tagged: taggedRows,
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
  }

  ReviewRow rowIn(String diveId, String key, String mediaId) => ReviewRow(
    key: key,
    candidate: suggestion.top.candidate,
    items: [
      ReviewItem(
        media: testMediaItem(id: mediaId, diveId: diveId),
        suggestion: suggestion,
        score: 0.71,
      ),
    ],
  );

  ReviewGroup diveOf(
    String diveId,
    int number, {
    List<ReviewRow> tagged = const [],
    List<ReviewRow> suggested = const [],
  }) => ReviewGroup(
    kind: ReviewGroupKind.dive,
    diveId: diveId,
    diveNumber: number,
    tagged: tagged,
    suggested: suggested,
  );

  Future<void> pumpLog(
    WidgetTester tester,
    List<ReviewGroup> groups, {
    Locale locale = const Locale('en'),
  }) async {
    saver = _Saver();
    await tester.pumpWidget(
      await mediaTestApp(
        locale: locale,
        overrides: [
          speciesReviewProvider(
            const LogReviewScope(),
          ).overrideWith((ref) async => groups),
          speciesReviewSaverProvider.overrideWithValue(saver),
          recordedNearbyListProvider.overrideWith((ref, request) async => null),
        ],
        home: const SpeciesReviewPage(scope: LogReviewScope()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final save = find.byKey(const ValueKey('species_review_save'));
  final appBarMenu = find.byKey(const ValueKey('species_review_answer_menu'));
  Finder item(String key) => find.byKey(ValueKey(key));

  Finder diveMenu(String diveId) => find.descendant(
    of: find.byKey(ValueKey('species_review_dive_$diveId')),
    matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
  );

  /// Taps a card's button, scrolled into view first: a card is tall.
  Future<void> tapOnCard(WidgetTester tester, String key) async {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, Finder menu, String key) async {
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(item(key));
    await tester.pumpAndSettle();
  }

  testWidgets('with only suggestions left, one dive\'s app bar offers Yes '
      'and No to all its suggestions, and nothing for tags', (tester) async {
    await pump(tester, suggested: suggestedRows);

    await tester.tap(appBarMenu);
    await tester.pumpAndSettle();
    expect(find.text('Yes to all suggestions'), findsOneWidget);
    expect(find.text('No to all suggestions'), findsOneWidget);
    expect(item('species_review_confirm_all_d1'), findsNothing);
  });

  testWidgets('Yes to all suggestions adds every suggestion, and only the '
      'suggestions, held until Save', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggested: suggestedRows);

    await choose(tester, appBarMenu, 'species_review_add_all_d1');
    expect(saver.saved, isEmpty);

    await tester.tap(save);
    await tester.pumpAndSettle();
    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(edits.decisionFor('g:2', 'c'), ReviewDecision.add);
    expect(edits.decisionFor('s:sp1', 'a'), isNull);
  });

  testWidgets('No to all suggestions dismisses the rest and keeps a row '
      'already answered', (tester) async {
    await pump(tester, suggested: suggestedRows);

    await tapOnCard(tester, 'species_review_keep_g:1');
    await choose(tester, appBarMenu, 'species_review_dismiss_all_d1');
    await tester.tap(save);
    await tester.pumpAndSettle();

    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(edits.decisionFor('g:2', 'c'), ReviewDecision.dismiss);
  });

  testWidgets('with everything answered, there is no menu', (tester) async {
    await pump(tester, suggested: suggestedRows);

    await choose(tester, appBarMenu, 'species_review_dismiss_all_d1');

    expect(find.byType(PopupMenuButton<ReviewAnswerAll>), findsNothing);
  });

  testWidgets('Yes to all the app\'s tags leaves the suggestions to answer', (
    tester,
  ) async {
    await pump(tester, taggedRows: [tagRow], suggested: suggestedRows);

    await choose(tester, appBarMenu, 'species_review_confirm_all_d1');

    await tester.tap(appBarMenu);
    await tester.pumpAndSettle();
    expect(item('species_review_confirm_all_d1'), findsNothing);
    expect(item('species_review_add_all_d1'), findsOneWidget);
    expect(item('species_review_dismiss_all_d1'), findsOneWidget);
  });

  testWidgets('on the whole log, a dive\'s menu answers that dive\'s '
      'suggestions only', (tester) async {
    await pumpLog(tester, [
      diveOf('d1', 1, suggested: [rowIn('d1', 'g:1', 'b')]),
      diveOf('d2', 2, suggested: [rowIn('d2', 'g:2', 'c')]),
    ]);

    await choose(tester, diveMenu('d1'), 'species_review_add_all_d1');
    await tester.tap(save);
    await tester.pumpAndSettle();

    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(edits.decisionFor('g:2', 'c'), isNull);
  });

  group('over several dives, the app bar answers them all', () {
    final twoDives = [
      diveOf('d1', 1, tagged: [tagRow], suggested: [rowIn('d1', 'g:1', 'b')]),
      diveOf('d2', 2, suggested: [rowIn('d2', 'g:2', 'c')]),
    ];

    testWidgets('it offers Yes and No to every dive\'s suggestions', (
      tester,
    ) async {
      await pumpLog(tester, twoDives);

      await tester.tap(appBarMenu);
      await tester.pumpAndSettle();
      expect(find.text('Yes to suggestions on every dive'), findsOneWidget);
      expect(find.text('No to suggestions on every dive'), findsOneWidget);
      // Only one dive has the app's tags: its own menu answers them.
      expect(item('species_review_confirm_all_dives'), findsNothing);
    });

    testWidgets('Yes to suggestions on every dive adds them and leaves the '
        'app\'s tags unanswered', (tester) async {
      await pumpLog(tester, twoDives);

      await choose(tester, appBarMenu, 'species_review_add_all_dives');
      expect(saver.saved, isEmpty);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final edits = saver.saved.single;
      expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
      expect(edits.decisionFor('g:2', 'c'), ReviewDecision.add);
      expect(edits.decisionFor('s:sp1', 'a'), isNull);
    });

    testWidgets('No to suggestions on every dive dismisses the rest, keeps '
        'an earlier answer, and then has nothing left to offer', (
      tester,
    ) async {
      // Dive 1 keeps a suggestion open after the one answered, so "every
      // dive" still names two dives.
      await pumpLog(tester, [
        diveOf(
          'd1',
          1,
          suggested: [rowIn('d1', 'g:1', 'b'), rowIn('d1', 'g:3', 'd')],
        ),
        diveOf('d2', 2, suggested: [rowIn('d2', 'g:2', 'c')]),
      ]);

      await tapOnCard(tester, 'species_review_keep_g:1');
      await choose(tester, appBarMenu, 'species_review_dismiss_all_dives');

      await tester.tap(appBarMenu);
      await tester.pumpAndSettle();
      expect(item('species_review_add_all_dives'), findsNothing);
      expect(item('species_review_dismiss_all_dives'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      await tester.tap(save);
      await tester.pumpAndSettle();
      final edits = saver.saved.single;
      expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
      expect(edits.decisionFor('g:3', 'd'), ReviewDecision.dismiss);
      expect(edits.decisionFor('g:2', 'c'), ReviewDecision.dismiss);
    });

    testWidgets('nothing for every dive when only one dive has '
        'suggestions', (tester) async {
      await pumpLog(tester, [
        diveOf('d1', 1, suggested: [rowIn('d1', 'g:1', 'b')]),
        diveOf('d2', 2, tagged: [tagRow]),
      ]);

      expect(appBarMenu, findsOneWidget);
      expect(
        find.descendant(
          of: appBarMenu,
          matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
        ),
        findsNothing,
      );
    });

    testWidgets('once one dive\'s suggestions are all answered, nothing is '
        'offered for every dive: only one dive is left', (tester) async {
      await pumpLog(tester, twoDives);

      await tapOnCard(tester, 'species_review_keep_g:1');

      // Only dive 1 has the app's tags, so the app bar has no menu left.
      expect(
        find.descendant(
          of: appBarMenu,
          matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
        ),
        findsNothing,
      );

      // Dive 2 still answers its own.
      await choose(tester, diveMenu('d2'), 'species_review_dismiss_all_d2');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        saver.saved.single.decisionFor('g:2', 'c'),
        ReviewDecision.dismiss,
      );
    });

    testWidgets('on a phone, in a longer language, nothing overflows', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.reset);
      await pumpLog(tester, twoDives, locale: const Locale('de'));
      expect(tester.takeException(), isNull);

      await tester.tap(appBarMenu);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final key in [
        'species_review_add_all_dives',
        'species_review_dismiss_all_dives',
      ]) {
        expect(tester.getBottomRight(item(key)).dx, lessThanOrEqualTo(320));
      }
    });
  });

  testWidgets('each dive\'s heading is a heading to a screen reader, and '
      'says how many of its species are answered', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpLog(tester, [
      diveOf('d1', 1, suggested: [rowIn('d1', 'g:1', 'b')]),
      diveOf('d2', 2, suggested: suggestedRows),
    ]);

    expect(
      tester.getSemantics(find.text('Dive 1, Unknown Site')),
      isSemantics(label: 'Dive 1, Unknown Site', isHeader: true),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('species_review_dive_d2')),
        matching: find.text('Answered 0 of 2'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('each card says whether the app tagged the species or only '
      'suggests it', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggested: suggestedRows);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('species_review_row_s:sp1_a')),
        matching: find.text('The app tagged this'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('species_review_row_g:1_b')),
        matching: find.text('The app suggests this'),
      ),
      findsOneWidget,
    );
  });

  group('a species tagged on some photos and only suggested on others', () {
    // One card: the rules make it one tagged row (issue #5996).
    final mixed = tagRow.copyWith(
      items: [
        ...tagRow.items,
        ReviewItem(
          media: testMediaItem(id: 'm', diveId: 'd1'),
          suggestion: suggestion,
          score: 0.71,
        ),
      ],
    );

    testWidgets('Yes to all the app\'s tags answers its tagged photos only', (
      tester,
    ) async {
      await pump(tester, taggedRows: [mixed], suggested: const []);
      await choose(tester, appBarMenu, 'species_review_confirm_all_d1');
      await tester.tap(save);
      await tester.pumpAndSettle();

      final edits = saver.saved.single;
      expect(edits.decisionFor('s:sp1', 'a'), ReviewDecision.confirm);
      expect(edits.decisionFor('s:sp1', 'm'), isNull);
    });

    testWidgets('No to all suggestions is offered for its suggested photo, '
        'and dismisses that one only', (tester) async {
      await pump(tester, taggedRows: [mixed], suggested: const []);
      await choose(tester, appBarMenu, 'species_review_dismiss_all_d1');
      await tester.tap(save);
      await tester.pumpAndSettle();

      final edits = saver.saved.single;
      expect(edits.decisionFor('s:sp1', 'm'), ReviewDecision.dismiss);
      expect(edits.decisionFor('s:sp1', 'a'), isNull);
    });
  });

  group('every dive means dives, not photos outside one', () {
    final sitePhotos = ReviewGroup(
      kind: ReviewGroupKind.sitePhotos,
      suggested: [
        ReviewRow(
          key: 'g:9',
          candidate: suggestion.top.candidate,
          items: [
            ReviewItem(
              media: testMediaItem(id: 'p', siteId: 's1'),
              suggestion: suggestion,
              score: 0.71,
            ),
          ],
        ),
      ],
      tagged: const [],
    );

    testWidgets('one dive and site photos offer nothing for every dive', (
      tester,
    ) async {
      await pumpLog(tester, [
        diveOf('d1', 1, suggested: [rowIn('d1', 'g:1', 'b')]),
        sitePhotos,
      ]);
      expect(
        find.descendant(
          of: appBarMenu,
          matching: find.byType(PopupMenuButton<ReviewAnswerAll>),
        ),
        findsNothing,
      );
    });

    testWidgets('No to suggestions on every dive leaves the site photos to '
        'answer', (tester) async {
      await pumpLog(tester, [
        diveOf('d1', 1, suggested: [rowIn('d1', 'g:1', 'b')]),
        diveOf('d2', 2, suggested: [rowIn('d2', 'g:2', 'c')]),
        sitePhotos,
      ]);
      await choose(tester, appBarMenu, 'species_review_dismiss_all_dives');
      await tester.tap(save);
      await tester.pumpAndSettle();

      final edits = saver.saved.single;
      expect(edits.decisionFor('g:1', 'b'), ReviewDecision.dismiss);
      expect(edits.decisionFor('g:2', 'c'), ReviewDecision.dismiss);
      expect(edits.decisionFor('g:9', 'p'), isNull);
    });
  });
}
