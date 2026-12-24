import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/presentation/chart/plan_waypoint_menu.dart';

import '../../../helpers/test_app.dart';

void main() {
  testWidgets('the waypoint menu offers the tanks in gas order (issue #5806)', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showWaypointMenu(
              context: context,
              globalPosition: const Offset(100, 100),
              tanks: const [
                DiveTank(id: 'rich', name: 'Rich', gasMix: GasMix(o2: 50)),
                DiveTank(
                  id: 'lean',
                  name: 'Lean',
                  gasMix: GasMix(o2: 18, he: 45),
                  order: 1,
                ),
              ],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.textContaining('Lean')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Rich')).dy),
    );
  });
}
