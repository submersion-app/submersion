import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_preview.dart';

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
    bool viaOpen = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    groups = ValueNotifier([
      group([row]),
    ]);
    edits = ValueNotifier(SpeciesReviewEdits.none);
    addTearDown(groups.dispose);
    addTearDown(edits.dispose);
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesReviewProvider(scope).overrideWith((ref) async {
            void reload() => ref.invalidateSelf();
            groups.addListener(reload);
            ref.onDispose(() => groups.removeListener(reload));
            return groups.value;
          }),
          reviewBoxProvider.overrideWith((ref, key) async => null),
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => openSpeciesReviewPreview(
                  context,
                  scope: scope,
                  groupId: 'd1',
                  rowKey: rowKey,
                  initialMediaId: initial,
                  where: 'Dive 42, Punta Sur',
                  edits: edits,
                ),
                child: const Text('open'),
              ),
            ),
          ),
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
}
