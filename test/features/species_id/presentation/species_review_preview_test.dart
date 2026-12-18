import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_photo.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_preview.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';

import '../../media/presentation/support/media_widget_harness.dart';
import '../data/identification_fixtures.dart';

/// The preview over Species to review (issue #5340): one photo large,
/// decided on its own, with the page's held decisions.
void main() {
  const scope = DiveReviewScope('d1');

  ReviewItem tagged(String id, double score) => ReviewItem(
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

  // reviewOrder: a (best), b, c.
  final row = ReviewRow(
    key: 's:sp1',
    species: const Species(
      id: 'sp1',
      commonName: 'Rock Beauty',
      category: SpeciesCategory.fish,
    ),
    items: [tagged('a', .9), tagged('b', .5), tagged('c', .4)],
  );
  final suggestion = groupSuggestions([identification('i1')], const []).single;
  final suggestedRow = ReviewRow(
    key: 'g:1',
    candidate: suggestion.top.candidate,
    items: [
      ReviewItem(
        media: testMediaItem(id: 's1', diveId: 'd1'),
        suggestion: suggestion,
        score: .7,
      ),
    ],
  );

  ReviewGroup group(List<ReviewRow> tagged, [List<ReviewRow>? suggested]) =>
      ReviewGroup(
        kind: ReviewGroupKind.dive,
        diveId: 'd1',
        diveNumber: 42,
        diveName: 'Punta Sur',
        tagged: tagged,
        suggested: suggested ?? [suggestedRow],
      );

  late ValueNotifier<List<ReviewGroup>> groups;
  late ValueNotifier<SpeciesReviewEdits> edits;

  Future<void> pump(
    WidgetTester tester, {
    String rowKey = 's:sp1',
    String initial = 'b',
    double width = 400,
    double height = 800,
    bool viaOpen = false,
    Locale locale = const Locale('en'),
    bool failing = false,
    String where = 'Dive 42, Punta Sur',
    ValueNotifier<bool>? nested,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    groups = ValueNotifier([
      group([row]),
    ]);
    edits = ValueNotifier(SpeciesReviewEdits.none);
    addTearDown(groups.dispose);
    addTearDown(edits.dispose);
    final page = Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => openSpeciesReviewPreview(
              context,
              scope: scope,
              groupId: 'd1',
              rowKey: rowKey,
              initialMediaId: initial,
              where: where,
              edits: edits,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      await mediaTestApp(
        locale: locale,
        overrides: [
          speciesReviewProvider(scope).overrideWith((ref) async {
            if (failing) throw StateError('database closed');
            void reload() => ref.invalidateSelf();
            groups.addListener(reload);
            ref.onDispose(() => groups.removeListener(reload));
            return groups.value;
          }),
          reviewBoxProvider.overrideWith((ref, key) async => null),
        ],
        // A nested navigator stands for the app's shell, which holds the
        // page while the root navigator holds the shell.
        home: nested == null
            ? page
            : ValueListenableBuilder(
                valueListenable: nested,
                builder: (_, shown, _) => shown
                    ? Navigator(
                        onGenerateRoute: (_) =>
                            MaterialPageRoute<void>(builder: (_) => page),
                      )
                    : const Text('elsewhere'),
              ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder key(String name) =>
      find.byKey(ValueKey('species_review_preview_$name'));
  String position(WidgetTester tester) =>
      tester.widget<Text>(key('position')).data!;

  testWidgets('opens on the given photo', (tester) async {
    await pump(tester);
    expect(position(tester), '2 of 3');
    expect(find.text('Rock Beauty'), findsOne);
  });

  testWidgets('next and previous step, and stop at the ends', (tester) async {
    await pump(tester, initial: 'a');
    expect(tester.widget<IconButton>(key('previous')).onPressed, isNull);
    await tester.tap(key('next'));
    await tester.pumpAndSettle();
    expect(position(tester), '2 of 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(position(tester), '3 of 3');
    expect(tester.widget<IconButton>(key('next')).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(position(tester), '2 of 3');
  });

  testWidgets('Yes answers this photo only and stays on it', (tester) async {
    await pump(tester);
    await tester.tap(key('yes'));
    await tester.pumpAndSettle();
    expect(edits.value.decisionFor('s:sp1', 'b'), ReviewDecision.confirm);
    expect(edits.value.decisionFor('s:sp1', 'a'), isNull);
    expect(edits.value.decisionFor('s:sp1', 'c'), isNull);
    expect(position(tester), '2 of 3');
    expect(find.text('Tagged'), findsOne);
    expect(key('undo'), findsOne);
  });

  testWidgets('Undo clears the photo\'s answer', (tester) async {
    await pump(tester);
    await tester.tap(key('no'));
    await tester.pumpAndSettle();
    expect(edits.value.decisionFor('s:sp1', 'b'), ReviewDecision.remove);
    expect(find.text('Not tagged'), findsOne);
    await tester.tap(key('undo'));
    await tester.pumpAndSettle();
    expect(edits.value.decisionFor('s:sp1', 'b'), isNull);
  });

  testWidgets('No on a suggestion dismisses it', (tester) async {
    await pump(tester, rowKey: 'g:1', initial: 's1');
    await tester.tap(key('no'));
    await tester.pumpAndSettle();
    expect(edits.value.decisionFor('g:1', 's1'), ReviewDecision.dismiss);
    expect(find.text('Dive 42, Punta Sur · The app suggests this'), findsOne);
  });

  testWidgets('the second line names where and that the app tagged it', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Dive 42, Punta Sur · The app tagged this'), findsOne);
  });

  testWidgets('a reload removing the photo on screen moves to the next', (
    tester,
  ) async {
    await pump(tester);
    groups.value = [
      group([
        row.copyWith(items: [row.items[0], row.items[2]]),
      ]),
    ];
    await tester.pumpAndSettle();
    expect(position(tester), '2 of 2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a reload removing the last photo moves to the previous', (
    tester,
  ) async {
    await pump(tester, initial: 'c');
    groups.value = [
      group([
        row.copyWith(items: [row.items[0], row.items[1]]),
      ]),
    ];
    await tester.pumpAndSettle();
    expect(position(tester), '2 of 2');
  });

  testWidgets('a reload removing the row closes the preview', (tester) async {
    await pump(tester);
    groups.value = [group(const [])];
    await tester.pumpAndSettle();
    expect(key('position'), findsNothing);
    expect(find.text('open'), findsOne);
  });

  testWidgets('Open in viewer asks nothing and hides Go to dive', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(key('yes'));
    await tester.pumpAndSettle();
    await tester.tap(key('open_viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsNothing);
    final viewer = tester.widget<MediaViewerPage>(find.byType(MediaViewerPage));
    expect(viewer.showGoToDive, isFalse);
    expect(viewer.initialMediaId, 'b');
    expect(edits.value.decisionFor('s:sp1', 'b'), ReviewDecision.confirm);
  });

  testWidgets('on a phone it opens full screen', (tester) async {
    await pump(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(key('position'), findsOne);
  });

  testWidgets('on a desktop it opens as a dialog', (tester) async {
    await pump(tester, width: 1280);
    expect(find.byType(Dialog), findsOne);
    expect(key('position'), findsOne);
  });

  testWidgets('the arrows still step after an answer given by keyboard', (
    tester,
  ) async {
    await pump(tester);
    for (var i = 0; i < 12; i++) {
      final focused = FocusManager.instance.primaryFocus?.context?.widget;
      if (focused is Focus &&
          find
              .ancestor(of: find.byWidget(focused), matching: key('yes'))
              .evaluate()
              .isNotEmpty) {
        break;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(edits.value.decisionFor('s:sp1', 'b'), ReviewDecision.confirm);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(position(tester), '3 of 3');
  });

  testWidgets('in a right-to-left language the arrows follow the screen', (
    tester,
  ) async {
    await pump(tester, initial: 'a', locale: const Locale('ar'));
    final first = position(tester);
    // The next photo lies to the left.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(position(tester), isNot(first));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(position(tester), first);
  });

  testWidgets('a reload removing an earlier photo never shows the wrong one', (
    tester,
  ) async {
    await pump(tester);
    groups.value = [
      group([
        row.copyWith(items: [row.items[1], row.items[2]]),
      ]),
    ];
    await tester.pump();
    await tester.pump();
    // The page under the middle of the screen is the one shown.
    final middle = tester.view.physicalSize.width / 2;
    final shown = tester
        .widgetList<SpeciesReviewPhoto>(find.byType(SpeciesReviewPhoto))
        .where((w) {
          final rect = tester.getRect(find.byWidget(w));
          return rect.left <= middle && rect.right >= middle;
        })
        .single;
    expect(shown.item.media.id, 'b');
  });

  testWidgets(
    'a row removed under the viewer closes the preview once the viewer does',
    (tester) async {
      await pump(tester);
      await tester.tap(key('open_viewer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      groups.value = [group(const [])];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // The viewer on top stays; the preview under it waits.
      expect(find.byType(MediaViewerPage), findsOne);
      Navigator.of(tester.element(find.byType(MediaViewerPage))).pop();
      await tester.pumpAndSettle();
      // Back from the viewer, the preview finds its row gone and closes.
      expect(
        find.byKey(
          const ValueKey('species_review_preview_position'),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(find.text('open'), findsOne);
    },
  );

  testWidgets('a review that cannot be read closes the preview', (
    tester,
  ) async {
    await pump(tester, failing: true);
    expect(key('position'), findsNothing);
    expect(find.text('open'), findsOne);
  });

  testWidgets('a swipe steps to the next photo, and Yes answers that one', (
    tester,
  ) async {
    await pump(tester);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(position(tester), '3 of 3');
    await tester.tap(key('yes'));
    await tester.pumpAndSettle();
    expect(edits.value.decisionFor('s:sp1', 'c'), ReviewDecision.confirm);
    expect(edits.value.decisionFor('s:sp1', 'b'), isNull);
  });

  testWidgets('in a small desktop window the dialog stays inside it', (
    tester,
  ) async {
    await pump(tester, width: 820, height: 560);
    expect(tester.takeException(), isNull);
    final dialog = tester.getRect(find.byType(Dialog));
    expect(dialog.left, greaterThanOrEqualTo(0));
    expect(dialog.top, greaterThanOrEqualTo(0));
    expect(dialog.right, lessThanOrEqualTo(820));
    expect(dialog.bottom, lessThanOrEqualTo(560));
    expect(key('position'), findsOne);
  });

  testWidgets('in a right-to-left language previous sits on the right and '
      'steps back', (tester) async {
    await pump(tester, locale: const Locale('ar'));
    final second = position(tester);
    expect(
      tester.getCenter(key('previous')).dx,
      greaterThan(tester.getCenter(key('next')).dx),
    );
    await tester.tap(key('previous'));
    await tester.pumpAndSettle();
    expect(position(tester), isNot(second));
    // The arrow key toward the same side steps the same way.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(position(tester), second);
  });

  testWidgets('a row removed under a dialog closes the preview, not the '
      'dialog', (tester) async {
    await pump(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(key('position')),
        builder: (_) => const AlertDialog(content: Text('over')),
      ),
    );
    await tester.pumpAndSettle();
    groups.value = [group(const [])];
    await tester.pumpAndSettle();
    expect(find.text('over'), findsOne);
    expect(
      find.byKey(
        const ValueKey('species_review_preview_position'),
        skipOffstage: false,
      ),
      findsNothing,
    );
  });

  testWidgets('a long dive name stays on one line in a phone\'s app bar', (
    tester,
  ) async {
    await pump(
      tester,
      width: 360,
      where: 'Dive 14872, The Canyon and Blue Hole at Dahab North Reef',
    );
    expect(tester.takeException(), isNull);
    final subtitle = find.textContaining('The Canyon');
    expect(tester.widget<Text>(subtitle).maxLines, 1);
    expect(tester.widget<Text>(find.text('Rock Beauty')).maxLines, 1);
  });

  testWidgets('Escape closes the full-screen preview', (tester) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('position'), findsNothing);
    expect(find.text('open'), findsOne);
  });

  testWidgets('two quick arrow presses step two photos', (tester) async {
    await pump(tester, initial: 'a', width: 1280);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(position(tester), '3 of 3');
  });

  testWidgets('on a desktop the dialog goes with the page that opened it', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pump(tester, width: 1280, nested: shown);
    expect(find.byType(Dialog), findsOne);
    shown.value = false;
    await tester.pumpAndSettle();
    expect(find.text('elsewhere'), findsOne);
    expect(find.byType(Dialog), findsNothing);
  });

  // Another species (issue #5854). The file's own group() builds a
  // ReviewGroup, so these share a block instead.
  {
    final another = find.byKey(
      const ValueKey('species_review_preview_another'),
    );

    testWidgets(
      'Another species names the photo from the app\'s possible matches, held '
      'until Save, with Undo',
      (tester) async {
        await pump(tester, rowKey: 'g:1', initial: 's1');

        await tester.tap(another);
        await tester.pumpAndSettle();
        expect(find.text('What is it?'), findsOne);
        // The suggestion's own species is not offered as its correction.
        expect(
          find.byKey(const ValueKey('species_review_match_2393681')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('species_review_match_5')));
        await tester.pumpAndSettle();

        expect(edits.value.decisionFor('g:1', 's1'), ReviewDecision.another);
        expect(
          edits.value.namedFor('g:1', 's1')!.candidate!.scientificName,
          'Sparisoma viride',
        );
        expect(find.text('Tagged as Stoplight Parrotfish'), findsOne);
        expect(another, findsNothing);

        await tester.tap(
          find.byKey(const ValueKey('species_review_preview_undo')),
        );
        await tester.pumpAndSettle();
        expect(edits.value.isEmpty, isTrue);
        expect(another, findsOne);
      },
    );

    testWidgets(
      'closing the Another species sheet without naming one leaves the photo '
      'open',
      (tester) async {
        await pump(tester, rowKey: 'g:1', initial: 's1');

        await tester.tap(another);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('species_review_search_all')),
          findsOne,
        );
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(edits.value.isEmpty, isTrue);
        expect(another, findsOne);
      },
    );

    testWidgets('Yes, No and Another species share a small phone in a '
        'long language', (tester) async {
      await pump(tester, width: 320, locale: const Locale('fr'));

      expect(tester.takeException(), isNull);
      for (final key in ['yes', 'no', 'another']) {
        expect(
          find.byKey(ValueKey('species_review_preview_$key')),
          findsOne,
          reason: key,
        );
      }
      expect(find.text('Autre espèce'), findsOne);
      // Open in viewer is too long to fit as text here: an icon that reads
      // it as its tooltip.
      final viewer = find.byKey(
        const ValueKey('species_review_preview_open_viewer'),
      );
      expect(tester.widget(viewer), isA<IconButton>());
      expect(find.byTooltip('Ouvrir dans la visionneuse'), findsOne);
      await tester.tap(viewer);
      await tester.pumpAndSettle();
      expect(find.byType(MediaViewerPage), findsOne);
    });

    testWidgets('Open in viewer keeps its label where it fits', (tester) async {
      // The test font draws every glyph a full em wide, so the label needs
      // a tablet's width here; a phone's real font fits it at 360.
      await pump(tester, width: 700);
      expect(
        tester.widget(
          find.byKey(const ValueKey('species_review_preview_open_viewer')),
        ),
        isA<AppBarTextAction>(),
      );
    });
  }
}
