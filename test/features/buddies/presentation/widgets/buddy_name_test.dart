import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';

/// A buddy's name followed by its suffix in muted brackets (issue #5795).
void main() {
  Future<void> pump(WidgetTester tester, Widget child, {double width = 400}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      );

  RichText rich(WidgetTester tester) =>
      tester.widget<RichText>(find.byType(RichText).first);

  testWidgets('draws the name then the suffix in brackets', (tester) async {
    await pump(tester, const BuddyName(name: 'Test Buddy', suffix: 'Egypt'));

    expect(rich(tester).text.toPlainText(), 'Test Buddy (Egypt)');
  });

  testWidgets('mutes the suffix with the onSurfaceVariant colour', (
    tester,
  ) async {
    await pump(tester, const BuddyName(name: 'Test Buddy', suffix: 'Egypt'));

    final scheme = Theme.of(tester.element(find.byType(BuddyName))).colorScheme;
    final spans = <TextSpan>[];
    rich(tester).text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains('Egypt')) {
        spans.add(span);
      }
      return true;
    });
    expect(spans.single.style?.color, scheme.onSurfaceVariant);
    expect(spans.single.style?.fontWeight, FontWeight.normal);
  });

  testWidgets('draws the bare name without a suffix', (tester) async {
    await pump(tester, const BuddyName(name: 'Test Buddy', suffix: '  '));

    expect(rich(tester).text.toPlainText(), 'Test Buddy');
  });

  testWidgets('of(buddy) reads the name and suffix', (tester) async {
    final buddy = Buddy(
      id: 'b1',
      name: 'Test Buddy',
      nameSuffix: 'Mexico',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await pump(tester, BuddyName.of(buddy));

    expect(rich(tester).text.toPlainText(), 'Test Buddy (Mexico)');
  });

  testWidgets('a long name and suffix fit a narrow width without overflow', (
    tester,
  ) async {
    await pump(tester, BuddyName(name: 'A' * 40, suffix: 'B' * 60), width: 160);

    expect(tester.takeException(), isNull);
  });

  testWidgets('with no line limit a long name wraps, its suffix kept', (
    tester,
  ) async {
    await pump(
      tester,
      const BuddyName(
        name: 'Maximiliana Konstantinopoulou-Hohenberg',
        suffix: 'Egypt liveaboard',
        maxLines: null,
      ),
      width: 160,
    );

    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText).first,
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(tester.getSize(find.byType(BuddyName)).height, greaterThan(40));
  });

  testWidgets('one line by default, ellipsized', (tester) async {
    await pump(
      tester,
      const BuddyName(
        name: 'Maximiliana Konstantinopoulou-Hohenberg',
        suffix: 'Egypt liveaboard',
      ),
      width: 160,
    );

    expect(rich(tester).maxLines, 1);
    expect(rich(tester).overflow, TextOverflow.ellipsis);
  });

  testWidgets('its semantics label is the full label', (tester) async {
    await pump(tester, const BuddyName(name: 'Test Buddy', suffix: 'Egypt'));

    expect(find.bySemanticsLabel('Test Buddy (Egypt)'), findsOneWidget);
  });
}
