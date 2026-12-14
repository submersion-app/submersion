import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

/// The overhead issues read with their numbers (issue #5534).
const _units = UnitFormatter(AppSettings());

Future<String> _message(WidgetTester tester, PlanIssue issue) async {
  late String message;
  await tester.pumpWidget(
    testApp(
      // The labels below are English.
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

PlanIssue _issue(
  PlanIssueType type, {
  double? value,
  double? threshold,
  int? atRuntime,
}) => PlanIssue(
  type: type,
  severity: PlanIssueSeverity.critical,
  message: '',
  value: value,
  threshold: threshold,
  atRuntime: atRuntime,
);

void main() {
  testWidgets('a shortfall names the gas held, needed and the minute', (
    tester,
  ) async {
    final message = await _message(
      tester,
      _issue(
        PlanIssueType.overheadShortfall,
        value: 327,
        threshold: 3570,
        atRuntime: 30 * 60 + 40,
      ),
    );
    expect(message, contains(_units.formatVolume(327)));
    expect(message, contains(_units.formatVolume(3570)));
    expect(message, contains('30'));
  });

  testWidgets('a team shortfall names the donor and the partner', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.overheadShortfall,
        severity: PlanIssueSeverity.critical,
        message: '',
        value: 327,
        threshold: 3570,
        atRuntime: 30 * 60,
        people: [
          PlanIssuePerson.buddy(name: 'Ana', number: 1),
          PlanIssuePerson.buddy(name: 'Ben', number: 2),
        ],
      ),
    );
    expect(message, contains('Ana'));
    expect(message, contains('Ben'));
    expect(message, contains(_units.formatVolume(3570)));
  });

  testWidgets('the diver the plan is for reads as You in a team shortfall', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.overheadShortfall,
        severity: PlanIssueSeverity.critical,
        message: '',
        value: 327,
        threshold: 3570,
        atRuntime: 30 * 60,
        people: [
          PlanIssuePerson.planDiver(),
          PlanIssuePerson.buddy(name: 'Ben', number: 1),
        ],
      ),
    );
    expect(message, contains('You'));
    expect(message, contains('Ben'));
  });

  testWidgets('a buddy without a name reads as Diver n, never as You', (
    tester,
  ) async {
    final message = await _message(
      tester,
      const PlanIssue(
        type: PlanIssueType.overheadShortfall,
        severity: PlanIssueSeverity.critical,
        message: '',
        value: 327,
        threshold: 3570,
        atRuntime: 30 * 60,
        people: [
          PlanIssuePerson.buddy(name: '', number: 2),
          PlanIssuePerson.planDiver(),
        ],
      ),
    );
    expect(message, contains('Diver 2'));
    expect('You'.allMatches(message), hasLength(1));
  });

  testWidgets('past the turn names the turn and the end of the way in', (
    tester,
  ) async {
    final message = await _message(
      tester,
      _issue(PlanIssueType.overheadPastTurn, value: 24.2, threshold: 18.9),
    );
    expect(message, contains('18'));
    expect(message, contains('25'));
  });

  testWidgets('current that cuts the team off has its own text', (
    tester,
  ) async {
    final message = await _message(
      tester,
      _issue(PlanIssueType.overheadBlockedByCurrent),
    );
    expect(message, isNotEmpty);
  });

  testWidgets('an ascent not covered names both volumes', (tester) async {
    final message = await _message(
      tester,
      _issue(
        PlanIssueType.overheadAscentNotCovered,
        value: 400,
        threshold: 900,
      ),
    );
    expect(message, contains(_units.formatVolume(400)));
    expect(message, contains(_units.formatVolume(900)));
  });
}
