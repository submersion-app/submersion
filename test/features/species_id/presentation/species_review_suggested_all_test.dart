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

/// The Suggested section answers all its rows at once too (issue #5762):
/// once Yes to all and Save confirm the app's tags, the suggestions left
/// keep the dive's "to review" link, and had no bulk answer of their own.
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

  final heading = find.byKey(
    const ValueKey('species_review_suggested_heading_d1'),
  );
  final yesToAll = find.byKey(const ValueKey('species_review_add_all_d1'));
  final noToAll = find.byKey(const ValueKey('species_review_dismiss_all_d1'));
  final save = find.byKey(const ValueKey('species_review_save'));

  testWidgets('with only suggestions left, the section heading offers Yes '
      'to all and No to all', (tester) async {
    await pump(tester, suggested: suggestedRows);

    expect(find.text('The app thinks these might be'), findsOneWidget);
    expect(find.descendant(of: heading, matching: yesToAll), findsOneWidget);
    expect(find.descendant(of: heading, matching: noToAll), findsOneWidget);
    expect(find.text('Yes to all'), findsOneWidget);
    expect(find.text('No to all'), findsOneWidget);
  });

  testWidgets('Yes to all adds every suggestion, and only the suggestions, '
      'held until Save', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggested: suggestedRows);

    await tester.tap(yesToAll);
    await tester.pumpAndSettle();
    expect(saver.saved, isEmpty);

    await tester.tap(save);
    await tester.pumpAndSettle();
    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(edits.decisionFor('g:2', 'c'), ReviewDecision.add);
    expect(edits.decisionFor('s:sp1', 'a'), isNull);
  });

  testWidgets('No to all dismisses the rest and keeps a row already '
      'answered', (tester) async {
    await pump(tester, suggested: suggestedRows);

    await tester.tap(find.byKey(const ValueKey('species_review_keep_g:1')));
    await tester.pumpAndSettle();
    await tester.tap(noToAll);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(edits.decisionFor('g:2', 'c'), ReviewDecision.dismiss);
  });

  testWidgets('with every suggestion answered, neither has anything left to '
      'do', (tester) async {
    await pump(tester, suggested: suggestedRows);

    await tester.tap(noToAll);
    await tester.pumpAndSettle();

    expect(tester.widget<TextButton>(yesToAll).onPressed, isNull);
    expect(tester.widget<TextButton>(noToAll).onPressed, isNull);
  });

  testWidgets('the tagged section\'s Yes to all leaves the suggestions '
      'unanswered', (tester) async {
    await pump(tester, taggedRows: [tagRow], suggested: suggestedRows);

    await tester.tap(
      find.byKey(const ValueKey('species_review_confirm_all_d1')),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<TextButton>(yesToAll).onPressed, isNotNull);
    expect(tester.widget<TextButton>(noToAll).onPressed, isNotNull);
  });

  testWidgets('on the whole log, a dive\'s Yes to all answers that dive\'s '
      'suggestions only', (tester) async {
    saver = _Saver();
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
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesReviewProvider(const LogReviewScope()).overrideWith(
            (ref) async => [
              ReviewGroup(
                kind: ReviewGroupKind.dive,
                diveId: 'd1',
                diveNumber: 1,
                tagged: const [],
                suggested: [rowIn('d1', 'g:1', 'b')],
              ),
              ReviewGroup(
                kind: ReviewGroupKind.dive,
                diveId: 'd2',
                diveNumber: 2,
                tagged: const [],
                suggested: [rowIn('d2', 'g:2', 'c')],
              ),
            ],
          ),
          speciesReviewSaverProvider.overrideWithValue(saver),
          recordedNearbyListProvider.overrideWith((ref, request) async => null),
        ],
        home: const SpeciesReviewPage(scope: LogReviewScope()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(yesToAll);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    final edits = saver.saved.single;
    expect(edits.decisionFor('g:1', 'b'), ReviewDecision.add);
    expect(edits.decisionFor('g:2', 'c'), isNull);
  });

  testWidgets('each section title is a heading to a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, taggedRows: [tagRow], suggested: suggestedRows);

    for (final title in [
      'The app tagged these',
      'The app thinks these might be',
    ]) {
      expect(
        tester.getSemantics(find.text(title)),
        matchesSemantics(label: title, isHeader: true),
      );
    }
    handle.dispose();
  });

  group('at any width', () {
    Future<void> at(WidgetTester tester, double width, Locale locale) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.reset);
      await pump(tester, suggested: suggestedRows, locale: locale);
    }

    testWidgets('a long heading and both buttons fit without overflow', (
      tester,
    ) async {
      await at(tester, 320, const Locale('de'));

      expect(tester.takeException(), isNull);
      final width = tester.getSize(heading).width;
      expect(tester.getBottomRight(yesToAll).dx, lessThanOrEqualTo(width));
      expect(tester.getBottomRight(noToAll).dx, lessThanOrEqualTo(width));
    });

    testWidgets('on a desktop both buttons sit beside the heading', (
      tester,
    ) async {
      await at(tester, 1000, const Locale('en'));

      final title = find.text('The app thinks these might be');
      for (final button in [yesToAll, noToAll]) {
        expect(
          tester.getTopLeft(button).dy,
          lessThan(tester.getBottomLeft(title).dy),
        );
        expect(
          tester.getTopLeft(button).dx,
          greaterThan(tester.getTopRight(title).dx),
        );
      }
    });
  });
}
