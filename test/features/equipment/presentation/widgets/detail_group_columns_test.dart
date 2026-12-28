import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/equipment/presentation/widgets/detail_group_columns.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';

import '../../../../helpers/detail_row_finders.dart';

/// The gear Details card's named groups (issue #6209): side by side where
/// the card is wide, stacked where it is not, each column with its own
/// label column.
void main() {
  DetailGroup group(String title, List<(String, String)> rows) => DetailGroup(
    title: title,
    rows: [for (final (l, v) in rows) DetailRow.text(label: l, value: v)],
  );

  final about = group('About', [('Status', 'Active'), ('Brand', 'XDEEP')]);
  final spec = group('Specification', [
    ('A much longer specification label', 'Frameless'),
  ]);
  final purchase = group('Purchase', [('Purchase Price', '89.00')]);

  Future<void> pump(
    WidgetTester tester,
    double width,
    List<DetailGroup> groups,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: DetailGroupColumns(groups: groups),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Offset at(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text));

  testWidgets('three groups sit in three columns from 840', (tester) async {
    await pump(tester, 840, [about, spec, purchase]);

    expect(at(tester, 'About').dx, 0);
    // Three equal columns with 24 between them.
    expect(at(tester, 'Specification').dx, 288);
    expect(at(tester, 'Purchase').dx, 576);
    expect(at(tester, 'Specification').dy, at(tester, 'About').dy);
    expect(at(tester, 'Purchase').dy, at(tester, 'About').dy);
  });

  testWidgets('below 840, About and Purchase share the first of two columns', (
    tester,
  ) async {
    await pump(tester, 839, [about, spec, purchase]);

    expect(at(tester, 'Purchase').dx, at(tester, 'About').dx);
    expect(at(tester, 'Purchase').dy, greaterThan(at(tester, 'Brand').dy));
    expect(at(tester, 'Specification').dx, greaterThan(400));
    expect(at(tester, 'Specification').dy, at(tester, 'About').dy);
  });

  testWidgets('two columns hold from 540', (tester) async {
    await pump(tester, 540, [about, spec, purchase]);
    expect(at(tester, 'Specification').dx, 282);
  });

  testWidgets('below 540 the groups stack in order', (tester) async {
    await pump(tester, 539, [about, spec, purchase]);

    expect(at(tester, 'Specification').dx, at(tester, 'About').dx);
    expect(at(tester, 'Purchase').dx, at(tester, 'About').dx);
    expect(at(tester, 'About').dy, lessThan(at(tester, 'Specification').dy));
    expect(at(tester, 'Specification').dy, lessThan(at(tester, 'Purchase').dy));
  });

  testWidgets('two groups take a column each wherever two fit', (tester) async {
    await pump(tester, 900, [about, purchase]);

    expect(at(tester, 'About').dx, 0);
    expect(at(tester, 'Purchase').dx, 462);
    expect(at(tester, 'Purchase').dy, at(tester, 'About').dy);
  });

  testWidgets('one group spans the card and has no heading', (tester) async {
    await pump(tester, 900, [about]);

    expect(find.text('About'), findsNothing);
    expect(find.text('Status'), findsOneWidget);
    expect(tester.getSize(find.byType(DetailGroupColumns)).width, 900);
  });

  testWidgets('no groups draw nothing', (tester) async {
    await pump(tester, 900, const []);
    expect(tester.getSize(find.byType(DetailGroupColumns)).height, 0);
  });

  testWidgets('stacked, every row shares one label column', (tester) async {
    await pump(tester, 400, [about, spec, purchase]);

    final column = detailValueLeft(tester, 'Status');
    expect(detailValueLeft(tester, 'Brand'), column);
    expect(detailValueLeft(tester, 'Purchase Price'), column);
  });

  testWidgets('side by side, each column has its own label column', (
    tester,
  ) async {
    await pump(tester, 900, [about, spec, purchase]);

    // About's rows line up with each other.
    expect(detailValueLeft(tester, 'Brand'), detailValueLeft(tester, 'Status'));
    // The long label next door does not push About's values out.
    final aboutIndent = detailValueLeft(tester, 'Status');
    final specIndent =
        detailValueLeft(tester, 'A much longer specification label') -
        at(tester, 'Specification').dx;
    expect(aboutIndent, lessThan(specIndent));
  });
}
