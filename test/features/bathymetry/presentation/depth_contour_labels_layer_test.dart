import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/bathymetry/domain/contour_label_path.dart';
import 'package:submersion/features/bathymetry/presentation/depth_contour_labels_layer.dart';

import '../../../helpers/test_app.dart';

void main() {
  // An east-west line right across a Key Largo view.
  const path = ContourLabelPath(
    points: [LatLng(25.05, -80.45), LatLng(25.05, -80.29)],
    label: '10 m',
    isMajor: true,
  );

  Future<void> pumpLabels(WidgetTester tester, {double rotation = 0}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        child: FlutterMap(
          options: MapOptions(
            initialCenter: const LatLng(25.05, -80.37),
            initialZoom: 13,
            initialRotation: rotation,
          ),
          children: const [
            DepthContourLabelsLayer(paths: [path]),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('writes the depth along the line, more than once', (
    tester,
  ) async {
    await pumpLabels(tester);
    expect(find.text('10 m'), findsWidgets);
    expect(
      find.text('10 m').evaluate().length,
      greaterThan(1),
      reason: 'the halo and the fill are two texts per label',
    );
  });

  testWidgets('labels stay upright on a rotated map', (tester) async {
    await pumpLabels(tester, rotation: 150);
    final turns = tester.widgetList<Transform>(
      find.descendant(
        of: find.byType(DepthContourLabelsLayer),
        matching: find.byType(Transform),
      ),
    );
    expect(turns, isNotEmpty);
    for (final t in turns) {
      // The rotation part of the matrix: cos(angle) is never negative.
      expect(t.transform.storage[0], greaterThanOrEqualTo(-1e-9));
    }
    expect(find.text('10 m'), findsWidgets);
  });

  testWidgets('a path off screen writes nothing', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        child: FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(0, 0),
            initialZoom: 13,
          ),
          children: const [
            DepthContourLabelsLayer(paths: [path]),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('10 m'), findsNothing);
  });
}
