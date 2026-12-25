import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/router/retired_planning_tools.dart';

/// Where the addresses of removed Planning tools go (issue #6135).
void main() {
  test('the hub address of a retired tool goes to the planner', () {
    expect(
      retiredPlanningToolRedirect(Uri.parse('/planning?tool=deco-calculator')),
      '/planning/dive-planner',
    );
    expect(
      retiredPlanningToolRedirect(
        Uri.parse('/planning?tool=deco-calculator&x=1'),
      ),
      '/planning/dive-planner',
    );
  });

  test('a tool that still exists is left alone', () {
    expect(
      retiredPlanningToolRedirect(Uri.parse('/planning?tool=no-fly')),
      isNull,
    );
    expect(retiredPlanningToolRedirect(Uri.parse('/planning')), isNull);
  });

  test('a child route is never redirected, so there is no loop', () {
    expect(
      retiredPlanningToolRedirect(
        Uri.parse('/planning/dive-planner?tool=deco-calculator'),
      ),
      isNull,
    );
  });

  test('every retired tool goes somewhere other than itself', () {
    for (final entry in kRetiredPlanningToolLocations.entries) {
      expect(entry.value, isNot(contains(entry.key)));
      expect(retiredPlanningToolRedirect(Uri.parse(entry.value)), isNull);
    }
  });
}
