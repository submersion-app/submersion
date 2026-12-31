import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/equipment/presentation/widgets/gear_marks_line.dart';

/// The line under a gear alert's name keeps the marks whole (issue #5622).
void main() {
  Future<void> pumpLine(WidgetTester tester, double width) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: const GearMarksLine(
              marks: 'S/N FB-2019-004512',
              serviceKind: 'Hydrostatic test',
              style: TextStyle(fontSize: 10),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('room for both: marks, then the service type', (tester) async {
    await pumpLine(tester, 800);
    expect(find.text('S/N FB-2019-004512'), findsOneWidget);
    expect(find.text(' · Hydrostatic test'), findsOneWidget);
  });

  testWidgets('a short line cuts the service type, not the marks', (
    tester,
  ) async {
    // 18 characters of marks at 10 px fit; the type does not.
    await pumpLine(tester, 220);
    final marks = tester.renderObject<RenderParagraph>(
      find.text('S/N FB-2019-004512'),
    );
    expect(marks.didExceedMaxLines, isFalse);
    expect(
      tester
          .renderObject<RenderParagraph>(find.text(' · Hydrostatic test'))
          .didExceedMaxLines,
      isTrue,
    );
  });

  testWidgets('marks longer than the line wrap whole, without the type', (
    tester,
  ) async {
    await pumpLine(tester, 800);
    final oneLine = tester.getSize(find.text('S/N FB-2019-004512')).height;
    await pumpLine(tester, 100);
    expect(find.text('S/N FB-2019-004512'), findsOneWidget);
    expect(find.textContaining('Hydrostatic'), findsNothing);
    final marks = tester.renderObject<RenderParagraph>(
      find.text('S/N FB-2019-004512'),
    );
    expect(marks.didExceedMaxLines, isFalse);
    expect(
      tester.getSize(find.text('S/N FB-2019-004512')).height,
      greaterThan(oneLine),
    );
  });
}
