import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';

/// Localized strings for the slate's overhead section (issue #5534).
class PlanSlateOverheadLabels {
  final String team;
  final String diver;
  final String start;
  final String turn;
  final String atTurn;
  final String worstCase;
  final String you;
  final String Function(int number) defaultName;
  final String sketch;
  final String entrance;
  final String turnMark;

  /// The method in one line: rule, stress factor, problem-solving minutes.
  final String Function(String rule, String stress, String minutes) assumptions;
  final String noRule;

  /// The turn time line, as the editor words it: turned by the rule, at the
  /// end of the way in when the rule was not reached, or without a rule;
  /// and its note when current changed the fraction.
  final String Function(String minutes) turnAt;
  final String Function(String minutes) turnEnd;
  final String turnNoRule;
  final String Function(String fraction) adjusted;
  final String disclaimer;

  /// An overhead warning, worded as the editor's warnings list words it.
  final String Function(PlanIssue issue, UnitFormatter units) warning;

  const PlanSlateOverheadLabels({
    required this.team,
    required this.diver,
    required this.start,
    required this.turn,
    required this.atTurn,
    required this.worstCase,
    required this.you,
    required this.defaultName,
    required this.sketch,
    required this.entrance,
    required this.turnMark,
    required this.assumptions,
    required this.noRule,
    required this.turnAt,
    required this.turnEnd,
    required this.turnNoRule,
    required this.adjusted,
    required this.disclaimer,
    required this.warning,
  });
}

/// One row of the slate's team table, in column order: name, start, turn by
/// rule, pressure at the turn, worst case as gas held over gas needed.
/// Top-level so tests can read it, as the other slate cells are.
List<String> planSlateOverheadCells(
  OverheadDiverResult result,
  String name,
  UnitFormatter units,
) => [
  name,
  units.formatPressure(result.diver.startBar),
  result.turnByRuleBar == null
      ? '--'
      : units.formatPressure(result.turnByRuleBar),
  units.formatPressure(result.pressureAtTurnBar),
  '${units.formatVolume(result.haveLiters)} / '
      '${result.needLiters.isFinite ? units.formatVolume(result.needLiters) : '--'}'
      '${result.covered ? '' : ' !'}',
];

/// The names of the team, as the slate prints them.
List<String> planSlateOverheadNames(
  OverheadOutcome outcome,
  PlanSlateOverheadLabels labels,
) {
  var buddy = 0;
  return [
    for (final d in outcome.divers)
      if (d.diver.isActive)
        labels.you
      else if (d.diver.name.trim().isEmpty)
        labels.defaultName(++buddy)
      else
        () {
          buddy++;
          return d.diver.name.trim();
        }(),
  ];
}

/// The slate's turn line for [outcome], worded as the editor's result.
String planSlateOverheadTurnLine(
  OverheadOutcome outcome,
  PlanSlateOverheadLabels labels,
) {
  final minutes = (outcome.turnSeconds / 60).floor().toString();
  final adjusted =
      outcome.currentFactor > 1 && outcome.adjustedFraction != null;
  return [
    outcome.fraction == null
        ? labels.turnNoRule
        : outcome.turnedByRule
        ? labels.turnAt(minutes)
        : labels.turnEnd(minutes),
    if (adjusted)
      labels.adjusted(
        '${formatFixedForDisplay(outcome.adjustedFraction! * 100, 1)} %',
      ),
  ].join('   ');
}

/// The slate's assumptions line for [outcome].
String planSlateOverheadAssumptions(
  OverheadOutcome outcome,
  PlanSlateOverheadLabels labels,
) => labels.assumptions(
  outcome.fraction == null
      ? labels.noRule
      : '${formatFixedForDisplay(outcome.fraction! * 100, 1)} %',
  formatFixedForDisplay(outcome.stressFactor, 2),
  outcome.problemSolvingMinutes.round().toString(),
);

/// The issues the team check raises, as the editor shows them.
const _overheadIssueTypes = {
  PlanIssueType.overheadShortfall,
  PlanIssueType.overheadPastTurn,
  PlanIssueType.overheadBlockedByCurrent,
  PlanIssueType.overheadAscentNotCovered,
};

/// The slate's overhead warnings among [issues], in their order, each with
/// whether it is critical: the team table alone can read as covered while
/// the way in runs past the turn or the ascent is short.
List<({String text, bool critical})> planSlateOverheadWarnings(
  List<PlanIssue> issues,
  UnitFormatter units,
  PlanSlateOverheadLabels labels,
) => [
  for (final issue in issues)
    if (_overheadIssueTypes.contains(issue.type))
      (
        text: labels.warning(issue, units),
        critical: issue.severity == PlanIssueSeverity.critical,
      ),
];

/// The overhead section of the slate: turn time, the overhead warnings
/// among [issues], team table, route sketch, assumptions and the
/// disclaimer.
List<pw.Widget> planSlateOverheadSection(
  OverheadOutcome outcome,
  UnitFormatter units,
  PlanSlateOverheadLabels labels, {
  List<PlanIssue> issues = const [],
  bool monochrome = false,
}) {
  pw.Widget cell(String text, {bool header = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 9,
        fontWeight: header ? pw.FontWeight.bold : null,
      ),
    ),
  );
  final names = planSlateOverheadNames(outcome, labels);
  final sketch = OverheadSketch.layout(
    outcome.route,
    turnSeconds: outcome.turnSeconds,
  );
  return [
    pw.Text(
      planSlateOverheadTurnLine(outcome, labels),
      style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
    ),
    // Red only for a critical warning, as the bailout gap prints.
    for (final warning in planSlateOverheadWarnings(issues, units, labels))
      pw.Text(
        monochrome ? '! ${warning.text}' : warning.text,
        style: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: !monochrome && warning.critical ? PdfColors.red900 : null,
        ),
      ),
    pw.SizedBox(height: 3),
    pw.Table(
      border: pw.TableBorder.all(width: 0.4),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.6),
        1: pw.FlexColumnWidth(1),
        2: pw.FlexColumnWidth(1),
        3: pw.FlexColumnWidth(1),
        4: pw.FlexColumnWidth(1.8),
      },
      children: [
        pw.TableRow(
          children: [
            cell(labels.diver, header: true),
            cell(labels.start, header: true),
            cell(labels.turn, header: true),
            cell(labels.atTurn, header: true),
            cell(labels.worstCase, header: true),
          ],
        ),
        for (final (i, d) in outcome.divers.indexed)
          pw.TableRow(
            children: [
              for (final text in planSlateOverheadCells(d, names[i], units))
                cell(text),
            ],
          ),
      ],
    ),
    if (!sketch.isEmpty) ...[
      pw.SizedBox(height: 6),
      pw.Text(
        labels.sketch,
        style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
      ),
      _sketch(sketch, labels),
    ],
    pw.SizedBox(height: 4),
    pw.Text(
      planSlateOverheadAssumptions(outcome, labels),
      style: const pw.TextStyle(fontSize: 8),
    ),
    pw.Text(
      labels.disclaimer,
      style: const pw.TextStyle(fontSize: 8, fontStyle: pw.FontStyle.italic),
    ),
  ];
}

const double _sketchWidth = 300;
const double _sketchHeight = 160;
const double _sketchMargin = 18;

/// The route sketch in black and grey, so it reads on a monochrome print:
/// the way in as a thick grey line, the exit dashed black over it.
pw.Widget _sketch(OverheadSketch sketch, PlanSlateOverheadLabels labels) {
  final frame = sketch.fit(_sketchWidth, _sketchHeight, _sketchMargin);
  // PDF y runs up from the bottom.
  PdfPoint at(SketchPoint p) {
    final m = frame.map(p);
    return PdfPoint(m.x, _sketchHeight - m.y);
  }

  final texts = <pw.Widget>[];
  void label(String text, SketchPoint p) {
    final m = frame.map(p);
    texts.add(
      pw.Positioned(
        left: m.x + 5,
        top: m.y - 12,
        child: pw.Text(text, style: const pw.TextStyle(fontSize: 7)),
      ),
    );
  }

  for (final MapEntry(key: name, value: point) in sketch.nodes.entries) {
    if (name == overheadEntranceNode) {
      label(labels.entrance, point);
    } else if (!name.startsWith('\u0000')) {
      label(name, point);
    }
  }
  if (sketch.turnPoint case final turn?) label(labels.turnMark, turn);

  return pw.SizedBox(
    width: _sketchWidth,
    height: _sketchHeight,
    child: pw.Stack(
      children: [
        pw.CustomPaint(
          size: const PdfPoint(_sketchWidth, _sketchHeight),
          painter: (canvas, size) {
            canvas
              ..setStrokeColor(PdfColors.grey500)
              ..setLineWidth(4);
            void stroke(SketchPassage p) {
              final points = p.points.map(at).toList();
              canvas.moveTo(points.first.x, points.first.y);
              for (final o in points.skip(1)) {
                canvas.lineTo(o.x, o.y);
              }
              canvas.strokePath();
            }

            sketch.passages.forEach(stroke);
            canvas
              ..setStrokeColor(PdfColors.black)
              ..setLineWidth(1.2)
              ..setLineDashPattern([4, 3]);
            sketch.passages.where((p) => p.onExit).forEach(stroke);
            canvas
              ..setLineDashPattern()
              ..setFillColor(PdfColors.black);
            for (final MapEntry(key: name, value: point)
                in sketch.nodes.entries) {
              if (name.startsWith('\u0000')) continue;
              final o = at(point);
              canvas
                ..drawEllipse(o.x, o.y, 2.5, 2.5)
                ..fillPath();
            }
            if (sketch.turnPoint case final turn?) {
              final o = at(turn);
              canvas
                ..setLineWidth(1.5)
                ..moveTo(o.x - 4, o.y - 4)
                ..lineTo(o.x + 4, o.y + 4)
                ..moveTo(o.x - 4, o.y + 4)
                ..lineTo(o.x + 4, o.y - 4)
                ..strokePath();
            }
          },
        ),
        ...texts,
      ],
    ),
  );
}
