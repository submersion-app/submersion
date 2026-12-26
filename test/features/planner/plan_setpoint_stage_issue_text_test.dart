import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_app.dart';

const _units = UnitFormatter(AppSettings());

Future<String> _message(WidgetTester tester, PlanIssue issue) async {
  late String message;
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: Builder(
        builder: (context) {
          message = planIssueMessage(context, issue, _units);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return message;
}

void main() {
  testWidgets('an unreachable stage names its depth as the editor shows it', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.setpointStageUnreachable,
        severity: PlanIssueSeverity.warning,
        message: '',
        atDepth: 4.5,
        value: 1.6,
        threshold: 1.44,
      ),
    );
    expect(message, contains('at 4.5m'));
  });

  testWidgets('a stage under the diluent names what the diluent gives', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.setpointStageUnreachable,
        severity: PlanIssueSeverity.warning,
        message: '',
        atDepth: 50,
        value: 0.5,
        threshold: 1.08,
      ),
    );
    expect(
      message,
      'Setpoint 0.50 bar is below the 1.08 bar the diluent alone gives at 50m',
    );
  });
}
