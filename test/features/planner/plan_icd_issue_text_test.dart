import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_app.dart';

Future<String> _message(
  WidgetTester tester,
  PlanIssue issue, {
  Locale locale = const Locale('en'),
}) async {
  late String message;
  await tester.pumpWidget(
    testApp(
      locale: locale,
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
  testWidgets('a rise exactly at one fifth of the helium drop shows caution', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.icdRuleOfFifths,
        severity: PlanIssueSeverity.warning,
        message: 'fallback',
        atRuntime: 60,
        atDepth: 12,
        gasMix: GasMix(o2: 60),
        fromGasMix: GasMix(o2: 20, he: 50),
        icdHeliumDecreasePercent: 50,
        value: 10,
        threshold: 10,
      ),
    );
    expect(message, contains('ICD rule-of-fifths caution:'));
    expect(message, contains('nitrogen +10.0%, helium −50.0%'));
  });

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

  testWidgets('ICD warning uses the German translation', (tester) async {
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
      locale: const Locale('de'),
    );

    expect(
      message,
      'ICD-Fünftelregel (Verstoß): Tx 39/54 → EAN50 bei 21.0m '
      '(Laufzeit 60 s); Stickstoff +23.0%, Helium −54.0%',
    );
  });

  testWidgets('bailout ICD warning identifies the bailout schedule', (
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
        isBailout: true,
      ),
    );

    expect(message, startsWith('Bailout (open circuit):'));
    expect(message, contains('EAN50 at 21.0m'));
  });

  testWidgets('ICD warning uses the generated Hungarian depth wording', (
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
      locale: const Locale('hu'),
    );

    expect(message, contains('mélységben'));
    expect(message, isNot(contains('méteren')));
  });
}
