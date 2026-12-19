import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/figure/domain/figure_composer.dart';
import 'package:submersion/features/equipment/figure/domain/figure_model.dart';
import 'package:submersion/features/equipment/figure/domain/figure_view.dart';
import 'package:submersion/features/equipment/figure/presentation/diver_figure.dart';
import 'package:submersion/features/equipment/figure/presentation/figure_name_label.dart';

/// A camera tray's housing and lights are drawn for the tray (issue #5922):
/// they wear its number, a tap on one reports the tray's row, and selecting
/// the tray's row lights up all of them.
void main() {
  final rig = composeFigure(const [
    FigureItemInput(id: 'mask', type: EquipmentType.mask, name: 'Mask'),
    FigureItemInput(id: 'tray', type: EquipmentType.trayHandle, name: 'Tray'),
    FigureItemInput(
      id: 'housing',
      type: EquipmentType.housing,
      name: 'Housing',
      partOf: 'tray',
    ),
    FigureItemInput(
      id: 'light',
      type: EquipmentType.videoLight,
      name: 'Light',
      partOf: 'tray',
    ),
  ]);

  Future<void> pump(
    WidgetTester tester, {
    String? selectedItemId,
    ValueChanged<PlacedItem>? onItemTap,
  }) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DiverFigure(
              model: rig,
              semanticsLabel: 'Camera set',
              labelText: (p) => p.item.name,
              sideLabel: (view, count) =>
                  '${view == FigureView.front ? 'Front' : 'Back'} · $count',
              selectedItemId: selectedItemId,
              onItemTap: onItemTap,
              trayTitle: 'Also carried',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  FigureNameLabel label(WidgetTester tester, String id) =>
      tester.widget<FigureNameLabel>(find.byKey(ValueKey('figure-label-$id')));

  testWidgets('the parts wear the tray number', (tester) async {
    await pump(tester);
    expect(label(tester, 'housing').number, 2);
    expect(label(tester, 'light').number, 2);
  });

  testWidgets('selecting the tray row highlights every part drawn for it', (
    tester,
  ) async {
    await pump(tester, selectedItemId: 'tray');
    expect(label(tester, 'housing').selected, isTrue);
    expect(label(tester, 'light').selected, isTrue);
    expect(label(tester, 'mask').selected, isFalse);
  });

  testWidgets('a tap on a part reports the row it is listed under', (
    tester,
  ) async {
    PlacedItem? tapped;
    await pump(tester, onItemTap: (p) => tapped = p);
    await tester.tap(find.byKey(const ValueKey('figure-label-housing')));
    expect(tapped?.item.listedId, 'tray');
  });
}
