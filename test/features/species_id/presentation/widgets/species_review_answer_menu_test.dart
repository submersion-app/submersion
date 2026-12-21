import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_answer_menu.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// The menu that answers many species at once (issue #5996).
void main() {
  testWidgets('an answer chosen runs the answer shown, though the list '
      'changed while the menu was open', (tester) async {
    final ran = <String>[];
    ReviewAnswerAll answer(String name) => ReviewAnswerAll(
      key: ValueKey(name),
      label: name,
      onSelected: () => ran.add(name),
    );
    final answers = ValueNotifier([answer('a'), answer('b'), answer('c')]);
    addTearDown(answers.dispose);
    await tester.pumpWidget(
      await mediaTestApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              ValueListenableBuilder<List<ReviewAnswerAll>>(
                valueListenable: answers,
                builder: (context, list, _) =>
                    SpeciesReviewAnswerMenu(answers: list),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(PopupMenuButton<ReviewAnswerAll>));
    await tester.pumpAndSettle();

    // A reload answers the first two meanwhile: only the last is left.
    answers.value = [answer('c')];
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('c')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(ran, ['c']);
  });

  testWidgets('with nothing to answer there is no menu', (tester) async {
    await tester.pumpWidget(
      await mediaTestApp(
        home: const Scaffold(body: SpeciesReviewAnswerMenu(answers: [])),
      ),
    );
    expect(find.byType(PopupMenuButton<ReviewAnswerAll>), findsNothing);
  });
}
