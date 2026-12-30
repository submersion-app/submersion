import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_actions.dart';

import '../../helpers/test_app.dart';

void main() {
  Future<PlanSlatePdfFormat? Function()> open(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    PlanSlatePdfFormat? picked;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await showPlanSlateExportFormatSheet(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => picked;
  }

  for (final (name, size, scale) in [
    ('a phone held sideways', const Size(640, 360), 1.0),
    ('a short phone held sideways', const Size(568, 320), 1.0),
    ('large text on a phone held sideways', const Size(640, 360), 2.0),
    ('large text on an upright phone', const Size(360, 640), 2.0),
  ]) {
    testWidgets('both formats can be reached on $name', (tester) async {
      final picked = await open(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Graphic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Graphic'));
      await tester.pumpAndSettle();

      expect(picked(), PlanSlatePdfFormat.graphic);
    });
  }
}
