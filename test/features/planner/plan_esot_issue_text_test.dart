import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_app.dart';

/// The planner's ESOT issues read in the diver's language (#5254).

const _units = UnitFormatter(AppSettings());

Future<String> _message(WidgetTester tester, PlanIssue issue) async {
  late String message;
  await tester.pumpWidget(
    testApp(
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
  testWidgets('a dose over the day cap names the dose and the cap', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.esotHigh,
        severity: PlanIssueSeverity.warning,
        message: '',
        value: 523.4,
        threshold: 500,
      ),
    );
    expect(message, 'ESOT 523 over the 500 limit for this diving day');
  });

  testWidgets('a dose-limited run names the days it allows', (tester) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.esotRun,
        severity: PlanIssueSeverity.warning,
        message: '',
        value: 6,
        threshold: 5,
      ),
    );
    expect(message, 'Highest daily ESOT allows only 5 diving days in a run');
  });

  testWidgets('past 7 days it sends the diver to an advisor', (tester) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.esotRun,
        severity: PlanIssueSeverity.info,
        message: '',
        value: 8,
        threshold: 7,
      ),
    );
    expect(message, '7+ days: see a diving medical advisor');
  });
}
