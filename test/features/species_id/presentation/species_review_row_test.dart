import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/recorded_nearby_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_row.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_strip.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/arb/app_localizations_ar.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../media/presentation/support/media_widget_harness.dart';

/// A row of Species to review: a species and the strip of its photos
/// (issue #5340).
void main() {
  final l10n = AppLocalizationsEn();

  ReviewItem tagged(String id, {double? score}) => ReviewItem(
    media: testMediaItem(id: id, diveId: 'd1'),
    tag: MediaSpeciesTag(
      id: 't$id',
      mediaId: id,
      speciesId: 'sp1',
      createdAt: DateTime.utc(2026),
      unconfirmed: true,
    ),
    score: score,
  );

  ReviewRow row(int photos) => ReviewRow(
    key: 's:sp1',
    species: const Species(
      id: 'sp1',
      commonName: 'Rock Beauty',
      category: SpeciesCategory.fish,
    ),
    items: [for (var i = 0; i < photos; i++) tagged('m$i')],
  );

  group('stripSlots', () {
    test('fits every crop when there is room', () {
      expect(stripSlots(328, 3, tile: 56, gap: 6), (crops: 3, more: 0));
    });

    test('keeps the last slot for +N', () {
      expect(stripSlots(328, 40, tile: 56, gap: 6), (crops: 4, more: 36));
    });

    test('shows at least the +N tile on a tiny width', () {
      expect(stripSlots(40, 5, tile: 56, gap: 6), (crops: 0, more: 5));
    });

    test('a single crop on a tiny width still shows', () {
      expect(stripSlots(40, 1, tile: 56, gap: 6), (crops: 1, more: 0));
    });

    test('an unbounded width shows every crop', () {
      expect(stripSlots(double.infinity, 40), (crops: 40, more: 0));
    });
  });

  test('reviewOrder puts the best-scored item first', () {
    final r = ReviewRow(
      key: 's:sp1',
      items: [
        tagged('a', score: .2),
        tagged('b', score: .9),
        tagged('c', score: .5),
      ],
    );
    expect([for (final i in reviewOrder(r)) i.media.id], ['b', 'a', 'c']);
  });

  test('an answered crop reads in each language\'s own punctuation', () {
    expect(AppLocalizationsAr().speciesReview_photoAnswered('أ', 'ب'), 'أ، ب');
    expect(l10n.speciesReview_photoAnswered('a', 'b'), 'a, b');
  });

  test('the +N label takes every Arabic plural form', () {
    final ar = AppLocalizationsAr();
    expect(ar.speciesReview_moreLabel(2), 'صورتان أخريان');
    expect(ar.speciesReview_moreLabel(5), '5 صور أخرى');
    expect(ar.speciesReview_moreLabel(20), '20 صورة أخرى');
  });

  group('reviewRowResult', () {
    final r = row(3);
    SpeciesReviewEdits decide(List<bool> keeps) {
      var edits = SpeciesReviewEdits.none;
      for (var i = 0; i < keeps.length; i++) {
        edits = edits.decideItem(r, r.items[i], keep: keeps[i]);
      }
      return edits;
    }

    test('is null while a photo is undecided', () {
      expect(reviewRowResult(l10n, r, decide([true, true])), isNull);
    });

    test('reads Tagged when every photo is kept', () {
      expect(reviewRowResult(l10n, r, decide([true, true, true])), 'Tagged');
    });

    test('reads Not tagged when none is', () {
      expect(
        reviewRowResult(l10n, r, decide([false, false, false])),
        'Not tagged',
      );
    });

    test('reads how many when the answers differ', () {
      expect(
        reviewRowResult(l10n, r, decide([true, false, true])),
        'Tagged on 2 of 3',
      );
    });

    group('another species (issue #5854)', () {
      const lizardfish = NamedSpecies.species(
        Species(
          id: 'sp_lizardfish',
          commonName: 'Lizardfish',
          category: SpeciesCategory.fish,
        ),
      );

      test('reads the species named when every photo is that one', () {
        final edits = SpeciesReviewEdits.none.nameRow(r, lizardfish);
        expect(reviewRowResult(l10n, r, edits), 'Tagged as Lizardfish');
        expect(
          reviewRowResult(l10n, r, edits, nameOf: (_) => 'Shown name'),
          'Tagged as Shown name',
        );
      });

      test('reads how many when only some photos are another species', () {
        final edits = SpeciesReviewEdits.none
            .nameItem(r, r.items.first, lizardfish)
            .decideRow(r, keep: true);
        expect(reviewRowResult(l10n, r, edits), 'Another species on 1 of 3');
      });
    });
  });

  group('SpeciesReviewRowTile', () {
    late List<bool?> rowCalls;
    late List<int> opened;
    late int anotherCalls;

    Future<void> pump(
      WidgetTester tester,
      ReviewRow r, {
      double width = 360,
      SpeciesReviewEdits edits = SpeciesReviewEdits.none,
      double textScale = 1,
      Locale locale = const Locale('en'),
      bool tagged = true,
    }) async {
      rowCalls = [];
      opened = [];
      anotherCalls = 0;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        await mediaTestApp(
          locale: locale,
          overrides: [
            recordedNearbyListProvider.overrideWith((ref, _) async => null),
          ],
          home: Scaffold(
            body: MediaQuery.withClampedTextScaling(
              minScaleFactor: textScale,
              maxScaleFactor: textScale,
              child: ListView(
                children: [
                  SpeciesReviewRowTile(
                    row: r,
                    tagged: tagged,
                    edits: edits,
                    onRow: rowCalls.add,
                    onAnother: () => anotherCalls++,
                    onOpen: opened.add,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder crop(String id) =>
        find.byKey(ValueKey('species_review_crop_s:sp1_$id'));
    final more = find.byKey(const ValueKey('species_review_more_s:sp1'));

    testWidgets('a long split result wraps beside Undo on a small phone', (
      tester,
    ) async {
      final r = row(15);
      var edits = SpeciesReviewEdits.none;
      for (var i = 0; i < r.items.length; i++) {
        edits = edits.decideItem(r, r.items[i], keep: i < 12);
      }
      await pump(
        tester,
        r,
        width: 320,
        edits: edits,
        textScale: 1.3,
        locale: const Locale('de'),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Auf 12 von 15 Fotos markiert'), findsOne);
      expect(find.byKey(const ValueKey('species_review_undo_s:sp1')), findsOne);
    });

    testWidgets('Another species sits beside Yes and No and fits a small '
        'phone in a long language (issue #5854)', (tester) async {
      await pump(
        tester,
        row(3),
        width: 320,
        textScale: 1.3,
        locale: const Locale('de'),
      );
      expect(tester.takeException(), isNull);
      final another = find.byKey(
        const ValueKey('species_review_another_s:sp1'),
      );
      expect(
        find.descendant(of: another, matching: find.text('Andere Art')),
        findsOne,
      );

      await tester.tap(another);
      expect(anotherCalls, 1);
      expect(rowCalls, isEmpty);
    });

    testWidgets('a row named another species reads it, with Undo', (
      tester,
    ) async {
      final r = row(2);
      await pump(
        tester,
        r,
        edits: SpeciesReviewEdits.none.nameRow(
          r,
          const NamedSpecies.species(
            Species(
              id: 'sp_lizardfish',
              commonName: 'Lizardfish',
              category: SpeciesCategory.fish,
            ),
          ),
        ),
      );
      expect(find.text('Tagged as Lizardfish'), findsOne);
      expect(
        find.byKey(const ValueKey('species_review_another_s:sp1')),
        findsNothing,
      );
      expect(find.byIcon(Icons.change_circle), findsOne);
      expect(find.byKey(const ValueKey('species_review_undo_s:sp1')), findsOne);
    });

    testWidgets('a row of 40 photos on a phone is one line with +38', (
      tester,
    ) async {
      await pump(tester, row(1));
      final oneHigh = tester.getSize(find.byType(SpeciesReviewRowTile)).height;
      await pump(tester, row(40));

      expect(find.descendant(of: more, matching: find.text('+38')), findsOne);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'species_review_crop_',
              ),
        ),
        findsNWidgets(2),
      );
      expect(tester.getSize(find.byType(SpeciesReviewRowTile)).height, oneHigh);
      expect(find.bySemanticsLabel('38 more photos'), findsOne);
    });

    testWidgets('each crop reads its species and place', (tester) async {
      await pump(tester, row(3));
      expect(find.bySemanticsLabel('Rock Beauty, photo 2 of 3'), findsOne);
    });

    testWidgets('tapping the third crop opens index 2', (tester) async {
      await pump(tester, row(3));
      await tester.tap(crop('m2'));
      expect(opened, [2]);
    });

    testWidgets('tapping +N opens the first hidden photo', (tester) async {
      await pump(tester, row(40));
      await tester.tap(more);
      expect(opened, [2]);
    });

    testWidgets('a decided crop shows its badge', (tester) async {
      final r = row(3);
      await pump(
        tester,
        r,
        edits: SpeciesReviewEdits.none
            .decideItem(r, r.items[0], keep: true)
            .decideItem(r, r.items[1], keep: false),
      );
      expect(find.byKey(const ValueKey('species_review_badge_m0')), findsOne);
      expect(find.byKey(const ValueKey('species_review_badge_m1')), findsOne);
      expect(
        find.byKey(const ValueKey('species_review_badge_m2')),
        findsNothing,
      );
    });

    testWidgets('Yes and No answer the whole row', (tester) async {
      await pump(tester, row(2));
      expect(find.text('Yes'), findsOne);
      expect(find.byTooltip('Not Rock Beauty'), findsOne);
      await tester.tap(find.byKey(const ValueKey('species_review_keep_s:sp1')));
      await tester.tap(find.byKey(const ValueKey('species_review_drop_s:sp1')));
      expect(rowCalls, [true, false]);
    });

    testWidgets('a card asks whether the species is right, under the '
        'photos, and says the app tagged it (issue #5996)', (tester) async {
      await pump(tester, row(2));
      final question = find.text('Is this the right species?');
      expect(question, findsOne);
      expect(find.text('The app tagged this'), findsOne);
      expect(
        tester.getTopLeft(question).dy,
        greaterThan(tester.getBottomLeft(crop('m0')).dy),
      );
      expect(
        tester.getTopLeft(find.byType(FilledButton)).dy,
        greaterThan(tester.getBottomLeft(question).dy),
      );
    });

    testWidgets('a suggested species says the app suggests it', (tester) async {
      await pump(tester, row(2), tagged: false);
      expect(find.text('The app suggests this'), findsOne);
      expect(find.text('The app tagged this'), findsNothing);
    });

    testWidgets('the photos lead the card, larger than a strip\'s crops', (
      tester,
    ) async {
      await pump(tester, row(2));
      expect(tester.getSize(crop('m0')), const Size.square(kReviewCardCrop));
      expect(kReviewCardCrop, greaterThan(kReviewCrop));
    });

    testWidgets('an answered card folds to one line, with its icon', (
      tester,
    ) async {
      final r = row(3);
      await pump(tester, r);
      final open = tester.getSize(find.byType(SpeciesReviewRowTile)).height;
      await pump(
        tester,
        r,
        edits: SpeciesReviewEdits.none.decideRow(r, keep: true),
      );

      expect(
        tester.getSize(find.byType(SpeciesReviewRowTile)).height,
        lessThan(open / 2),
      );
      expect(find.text('Tagged'), findsOne);
      expect(find.byIcon(Icons.check_circle), findsOne);
      expect(find.text('Is this the right species?'), findsNothing);
      // One crop stays, and still opens the preview.
      await tester.tap(crop('m0'));
      expect(opened, [0]);
    });

    testWidgets('a card answered No reads Not tagged with a cross', (
      tester,
    ) async {
      final r = row(2);
      await pump(
        tester,
        r,
        edits: SpeciesReviewEdits.none.decideRow(r, keep: false),
      );
      expect(find.text('Not tagged'), findsOne);
      expect(find.byIcon(Icons.cancel), findsOne);
    });

    testWidgets('a settled row shows its result and Undo', (tester) async {
      final r = row(2);
      await pump(
        tester,
        r,
        edits: SpeciesReviewEdits.none
            .decideItem(r, r.items[0], keep: true)
            .decideItem(r, r.items[1], keep: false),
      );
      expect(find.text('Tagged on 1 of 2'), findsOne);
      expect(find.byIcon(Icons.rule), findsOne);
      await tester.tap(find.byKey(const ValueKey('species_review_undo_s:sp1')));
      expect(rowCalls, [null]);
    });

    testWidgets('a video crop opens like a photo', (tester) async {
      final r = row(1).copyWith(
        items: [
          ReviewItem(
            media: testMediaItem(id: 'v1', mediaType: MediaType.video),
            tag: tagged('v1').tag,
          ),
        ],
      );
      await pump(tester, r);
      await tester.tap(crop('v1'));
      expect(opened, [0]);
    });

    testWidgets('a crop opens from the keyboard', (tester) async {
      await pump(tester, row(3), width: 1000);
      for (var i = 0; i < 12; i++) {
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused != null &&
            find
                .ancestor(
                  of: find.byElementPredicate((e) => e == focused),
                  matching: crop('m0'),
                )
                .evaluate()
                .isNotEmpty) {
          break;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(opened, [0]);
    });

    testWidgets('a decided crop says its answer to a screen reader', (
      tester,
    ) async {
      final r = row(3);
      await pump(
        tester,
        r,
        edits: SpeciesReviewEdits.none
            .decideItem(r, r.items[0], keep: true)
            .decideItem(r, r.items[1], keep: false),
      );
      expect(
        find.bySemanticsLabel('Rock Beauty, photo 1 of 3, Tagged'),
        findsOne,
      );
      expect(
        find.bySemanticsLabel('Rock Beauty, photo 2 of 3, Not tagged'),
        findsOne,
      );
    });

    testWidgets('a three-digit +N fits its tile at twice the text size', (
      tester,
    ) async {
      await pump(tester, row(500), textScale: 2);
      expect(find.text('+498'), findsOne);
      final tile = tester.getRect(more);
      final text = tester.getRect(find.text('+498'));
      expect(text.width, lessThanOrEqualTo(tile.width));
      expect(text.height, lessThanOrEqualTo(tile.height));
      // One line, scaled down to fit, not broken over several.
      final paragraph = tester.renderObject<RenderParagraph>(find.text('+498'));
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5,
        ),
      );
    });

    testWidgets('a crop the app holds shows the animal, not the photo', (
      tester,
    ) async {
      final r = row(1).copyWith(
        items: [
          ReviewItem(
            media: testMediaItem(id: 'm0', diveId: 'd1'),
            tag: tagged('m0').tag,
            cropIdentificationId: 'i1',
          ),
        ],
      );
      await pump(tester, r);
      expect(
        find.descendant(
          of: crop('m0'),
          matching: find.byType(IdentificationCrop),
        ),
        findsOne,
      );
    });
  });

  group('reviewCropLabel without nameOf (issue #5996)', () {
    Future<String> labelOf(WidgetTester tester, NamedSpecies named) async {
      final r = row(1);
      late String label;
      await tester.pumpWidget(
        await mediaTestApp(
          home: Builder(
            builder: (context) {
              label = reviewCropLabel(
                context,
                row: r,
                name: 'Rock Beauty',
                edits: SpeciesReviewEdits.none.nameRow(r, named),
                index: 0,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return label;
    }

    String answered(String species) => l10n.speciesReview_photoAnswered(
      l10n.speciesReview_photoOf('Rock Beauty', 1, 1),
      l10n.speciesReview_resultNamedAs(species),
    );

    testWidgets('reads a species named by its own name', (tester) async {
      expect(
        await labelOf(
          tester,
          const NamedSpecies.species(
            Species(
              id: 'sp_lizardfish',
              commonName: 'Lizardfish',
              category: SpeciesCategory.fish,
            ),
          ),
        ),
        answered('Lizardfish'),
      );
    });

    testWidgets('reads a pack candidate named by its common name', (
      tester,
    ) async {
      expect(
        await labelOf(
          tester,
          const NamedSpecies.candidate(
            PackCandidate(
              gbifKey: 9,
              scientificName: 'Synodus intermedius',
              commonName: 'Sand Diver',
              category: SpeciesCategory.fish,
            ),
          ),
        ),
        answered('Sand Diver'),
      );
    });
  });
}
