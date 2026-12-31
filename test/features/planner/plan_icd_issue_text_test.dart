import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_app.dart';

Future<String> _message(WidgetTester tester, PlanIssue issue) async {
  late String message;
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: Builder(
        builder: (context) {
          message = planIssueMessage(
            context,
            issue,
            const UnitFormatter(AppSettings()),
          );
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return message;
}

void main() {
  testWidgets('ICD warning uses localized text and the selected depth units', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.icdRuleOfFifths,
        severity: PlanIssueSeverity.warning,
        message: 'fallback',
        atRuntime: 60,
        atDepth: 21,
        gasMix: GasMix(o2: 50),
        fromGasMix: GasMix(o2: 39, he: 54),
        icdHeliumDecreasePercent: 54,
        value: 23,
        threshold: 10.8,
      ),
    );

    expect(
      message,
      'ICD rule-of-fifths violation: Tx 39/54 → EAN50 at 21.0m '
      '(runtime 60s); nitrogen +23.0%, helium −54.0%',
    );
  });
}
