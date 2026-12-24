import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_card_ids.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_cards.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_stamp_card_editor.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_view.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/test_app.dart';

const stamp =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
    '<path d="M0 0L10 0L10 10Z" fill="#2a3f9c" fill-rule="evenodd"/></svg>';
const otherStamp =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
    '<path d="M0 0L10 0L0 10Z" fill="#b3261e" fill-rule="evenodd"/></svg>';

DiveCenter center({String? stampSvg}) => DiveCenter(
  id: 'dc1',
  name: 'Reef Divers',
  stampSvg: stampSvg,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

void main() {
  final photo = Uint8List.fromList([1, 2, 3]);
  late List<Uint8List> edited;

  setUp(() => edited = []);

  Future<EditSession<DiveCenter>> pump(
    WidgetTester tester,
    DiveCenter c, {
    Uint8List? picked,
    String? result,
    Size size = const Size(800, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(c);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: DiveCenterStampCardEditor(
            session: session,
            pickPhoto: (_) async => picked,
            editStamp: (_, bytes) async {
              edited.add(bytes);
              return result;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('with no stamp: a hint and Add stamp', (tester) async {
    await pump(tester, center());

    expect(find.textContaining('Photograph the stamp'), findsOneWidget);
    expect(find.text('Add stamp'), findsOneWidget);
    expect(find.text('Remove stamp'), findsNothing);
  });

  testWidgets('Add stamp: photo, then the editor, then the sitting holds it', (
    tester,
  ) async {
    final session = await pump(tester, center(), picked: photo, result: stamp);

    await tester.tap(find.text('Add stamp'));
    await tester.pumpAndSettle();

    expect(edited, [photo]);
    expect(session.valueOf(diveCenterStampField), stamp);
    expect(session.changedCardIds, {DiveCenterCardId.stamp.name});
    expect(find.byType(StampView), findsOneWidget);
  });

  testWidgets('a cancelled pick or edit changes nothing', (tester) async {
    final session = await pump(tester, center(stampSvg: stamp), picked: photo);

    await tester.tap(find.text('Replace stamp'));
    await tester.pumpAndSettle();

    expect(session.valueOf(diveCenterStampField), stamp);
    expect(session.changedCardIds, isEmpty);
  });

  testWidgets('Replace stamp swaps it, Remove stamp clears it', (tester) async {
    final session = await pump(
      tester,
      center(stampSvg: stamp),
      picked: photo,
      result: otherStamp,
    );

    await tester.tap(find.text('Replace stamp'));
    await tester.pumpAndSettle();
    expect(session.valueOf(diveCenterStampField), otherStamp);

    await tester.tap(find.text('Remove stamp'));
    await tester.pumpAndSettle();
    expect(session.valueOf(diveCenterStampField), isNull);
    expect(find.text('Add stamp'), findsOneWidget);
  });

  testWidgets('long labels fit at phone width', (tester) async {
    await pump(tester, center(stampSvg: stamp), size: const Size(320, 800));

    expect(tester.takeException(), isNull);
  });

  test('the Stamp card is optional and empty without a drawable stamp', () {
    final card = diveCenterEditCards[DiveCenterCardId.stamp]!;

    expect(diveCenterOptionalCards, contains(DiveCenterCardId.stamp));
    expect(card.isEmpty(center()), isTrue);
    expect(card.isEmpty(center(stampSvg: '<svg/>')), isTrue);
    expect(card.isEmpty(center(stampSvg: stamp)), isFalse);
  });
}
