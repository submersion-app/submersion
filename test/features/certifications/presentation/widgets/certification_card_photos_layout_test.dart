import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certifications/presentation/widgets/certification_card_photos_layout.dart';

void main() {
  const frontKey = Key('front');
  const backKey = Key('back');

  Widget photo(Key key) => AspectRatio(
    key: key,
    aspectRatio: 1.586,
    child: const ColoredBox(color: Colors.blue),
  );

  Future<void> pumpLayout(
    WidgetTester tester, {
    required double width,
    bool front = true,
    bool back = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: CertificationCardPhotosLayout(
                  front: front ? photo(frontKey) : null,
                  back: back ? photo(backKey) : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  const maxWidth = CertificationCardPhotosLayout.maxPhotoWidth;
  const gap = CertificationCardPhotosLayout.gap;
  const sideBySideAt =
      2 * CertificationCardPhotosLayout.minSideBySideWidth + gap;

  testWidgets('a wide pane puts front and back side by side, each capped '
      '(issue #5791)', (tester) async {
    await pumpLayout(tester, width: 1000);

    final front = tester.getRect(find.byKey(frontKey));
    final back = tester.getRect(find.byKey(backKey));

    expect(front.width, maxWidth);
    expect(back.width, maxWidth);
    expect(back.top, front.top);
    expect(back.left, front.right + gap);
  });

  testWidgets('a pane just wide enough for two shares the width between '
      'them', (tester) async {
    await pumpLayout(tester, width: sideBySideAt);

    final front = tester.getRect(find.byKey(frontKey));
    final back = tester.getRect(find.byKey(backKey));

    expect(front.width, CertificationCardPhotosLayout.minSideBySideWidth);
    expect(back.width, CertificationCardPhotosLayout.minSideBySideWidth);
    expect(back.top, front.top);
  });

  testWidgets('a pane too narrow for two stacks back below front, each '
      'capped', (tester) async {
    await pumpLayout(tester, width: sideBySideAt - 1);

    final front = tester.getRect(find.byKey(frontKey));
    final back = tester.getRect(find.byKey(backKey));

    expect(front.width, maxWidth);
    expect(back.width, maxWidth);
    expect(back.left, front.left);
    expect(back.top, front.bottom + gap);
  });

  testWidgets('a phone-width pane stacks the photos at its full width, as '
      'before (issue #966)', (tester) async {
    await pumpLayout(tester, width: 300);

    final front = tester.getRect(find.byKey(frontKey));
    final back = tester.getRect(find.byKey(backKey));

    expect(front.width, 300);
    expect(back.width, 300);
    expect(back.top, greaterThan(front.bottom));
  });

  testWidgets('a single photo on a wide pane is capped too', (tester) async {
    await pumpLayout(tester, width: 1000, back: false);

    expect(tester.getRect(find.byKey(frontKey)).width, maxWidth);
    expect(find.byKey(backKey), findsNothing);
  });

  testWidgets('only a back photo is laid out on its own', (tester) async {
    await pumpLayout(tester, width: 1000, front: false);

    expect(tester.getRect(find.byKey(backKey)).width, maxWidth);
    expect(find.byKey(frontKey), findsNothing);
  });

  testWidgets('no photos takes no space', (tester) async {
    await pumpLayout(tester, width: 1000, front: false, back: false);

    expect(
      tester.getSize(find.byType(CertificationCardPhotosLayout)).height,
      0,
    );
  });
}
