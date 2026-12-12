import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_closed_tag.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';

import '../../../../helpers/test_app.dart';

final _now = DateTime(2026);

DiveCenter _center({Uint8List? logo, bool closed = false}) => DiveCenter(
  id: 'c1',
  name: 'Toucan Diving',
  city: 'Kralendijk',
  country: 'Netherlands',
  rating: 4.5,
  affiliations: const ['PADI'],
  isPermanentlyClosed: closed,
  logo: logo,
  createdAt: _now,
  updatedAt: _now,
);

// A 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    testApp(
      locale: locale,
      overrides: [diveCenterDiveCountProvider.overrideWith((ref, id) => 3)],
      child: child,
    ),
  );
  await tester.pumpAndSettle();
}

EntityListLeadingShape _leadingShape(WidgetTester tester) =>
    tester.widget<EntityListItem>(find.byType(EntityListItem)).leading!.shape;

void main() {
  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    group('${mode.name} row', () {
      testWidgets('renders through EntityListItem', (tester) async {
        await _pump(tester, DiveCenterListItem(center: _center(), mode: mode));
        final item = tester.widget<EntityListItem>(find.byType(EntityListItem));
        expect(item.mode, mode);
        expect(item.title, 'Toucan Diving');
      });

      testWidgets('a logo draws as a rounded square', (tester) async {
        await _pump(
          tester,
          DiveCenterListItem(
            center: _center(logo: _png),
            mode: mode,
          ),
        );
        expect(_leadingShape(tester), EntityListLeadingShape.roundedSquare);
      });

      testWidgets('no logo draws a store icon in a circle', (tester) async {
        await _pump(tester, DiveCenterListItem(center: _center(), mode: mode));
        expect(_leadingShape(tester), EntityListLeadingShape.circle);
        expect(find.byIcon(Icons.store), findsOneWidget);
      });

      testWidgets('the dive count is localized', (tester) async {
        await _pump(
          tester,
          DiveCenterListItem(center: _center(), mode: mode),
          locale: const Locale('de'),
        );
        expect(find.text('3 dives'), findsNothing);
        expect(find.text('3 Tauchgänge'), findsOneWidget);
      });

      testWidgets('a screen reader hears the center name', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, DiveCenterListItem(center: _center(), mode: mode));
        expect(find.bySemanticsLabel(RegExp('^Toucan Diving')), findsOneWidget);
        handle.dispose();
      });

      testWidgets('a closed center is dimmed and tagged', (tester) async {
        await _pump(
          tester,
          DiveCenterListItem(center: _center(closed: true), mode: mode),
        );
        expect(find.byType(DiveCenterClosedTag), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byType(EntityListItem),
            matching: find.byWidgetPredicate(
              (w) => w is Opacity && w.opacity == kClosedDiveCenterOpacity,
            ),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(EntityListItem),
            matching: find.byWidgetPredicate(
              (w) => w is Opacity && w.opacity == kClosedDiveCenterOpacity,
            ),
          ),
          findsOneWidget,
        );
      });
    });
  }

  testWidgets('the detailed row shows rating and affiliations', (tester) async {
    await _pump(tester, DiveCenterListItem(center: _center()));
    expect(find.text('4.5'), findsOneWidget);
    expect(find.text('PADI'), findsOneWidget);
  });
}
