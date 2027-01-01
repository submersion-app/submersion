import 'package:collection/collection.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/services/pdf_templates/pdf_fonts.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/data/services/plan_slate_chart_layout.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/contingency_service.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart'
    show calculationPlan;
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';
import 'package:submersion/features/planner/domain/services/range_table_service.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';

part 'plan_slate_layout.dart';

/// Localized strings the slate needs (assembled from context.l10n at the
/// call site so the service stays context-free).
class PlanSlateLabels {
  final String runtimeTable;
  final String contingencies;
  final String Function(String gas) lostGasLabel;
  final String rangeTable;
  final String bailout;
  final String duration;
  final String depth;
  final String runtime;
  final String gas;
  final String turnAt;
  final String minGas;

  /// The gas table's column for the problem-solving gas held back at the
  /// bottom, which is not part of what the cylinder uses (#4475).
  final String problemSolving;

  /// What a back gas's Turn cell says when no turn rule applies (#3603).
  final String noTurnRule;

  /// What a back gas's Turn or Min gas cell says when the cylinder has no
  /// start pressure to work from (#3603).
  final String noStartPressure;

  /// What a back gas's Min gas cell says when the cylinder has no size
  /// (#3603).
  final String noVolume;
  final String gasLimitsNoStartPressure;
  final String base;

  /// The heading of the plan's notes (#3533), and its table's column for
  /// the note itself.
  final String notes;
  final String note;

  /// A duration in whole minutes, such as "12 min" (#2252).
  final String Function(String minutes) minutes;
  final String Function(String minutes) tts;
  final String rangeTableTts;

  /// The short "max" in front of the plan's deepest point in the header.
  final String maxPrefix;

  /// What the bailout section says when no carried gas reaches [depth], the
  /// deepest of them only reaching [deepestMod] (#3961).
  final String Function(String depth, String deepestMod) noEligibleBailoutGas;

  /// The overhead section's strings (issue #5534); null leaves it out.
  final PlanSlateOverheadLabels? overhead;

  /// Headings for the complete plan-context sections.
  final String cylinders;
  final String plannerSettings;

  /// A gas's name in the slate's language (issue #5744): air translates,
  /// mix designations do not. Defaults to the English [GasMix.name].
  final String Function(GasMix gas) gasName;
  final String Function(TankRole role, bool alsoBailout) tankRoleName;
  final Map<String, String> settingLabels;

  /// Reading labels matching the planner's per-cylinder gas rows.
  final String Function(String reading) problemSolvingReading;
  final String Function(String minutes) bailoutTts;
  final String requiredGas;
  final String usableGas;
  final String bailoutInsufficient;
  final String bailoutSchedule;
  final String Function(String depth) decoZoneFrom;
  final String Function(PlanIssue, UnitFormatter)? issueText;
  final String Function(double)? setpointFlag;
  final String ppO2;
  final String end;
  final String cylinderName, cylinderRole, cylinderSize, mean;
  final String reserve, pressure, warning, planLabel;
  final String cylinderStart;
  final String cylinderUsed;
  final String cylinderEnd;

  const PlanSlateLabels({
    required this.runtimeTable,
    required this.contingencies,
    required this.lostGasLabel,
    required this.rangeTable,
    required this.bailout,
    required this.duration,
    required this.depth,
    required this.runtime,
    required this.gas,
    required this.turnAt,
    required this.minGas,
    required this.problemSolving,
    required this.noTurnRule,
    required this.noStartPressure,
    required this.noVolume,
    this.gasLimitsNoStartPressure = 'Turn and min gas need a start pressure',
    required this.base,
    required this.notes,
    required this.note,
    required this.minutes,
    this.tts = _planSlateEnglishTts,
    this.rangeTableTts = 'Range table (TTS, min)',
    required this.maxPrefix,
    required this.noEligibleBailoutGas,
    this.cylinders = 'Cylinders',
    this.plannerSettings = 'Planner settings',
    this.overhead,
    this.gasName = planSlateEnglishGasName,
    this.tankRoleName = _planSlateEnglishTankRoleName,
    this.settingLabels = const {},
    this.problemSolvingReading = _planSlateEnglishProblemSolvingReading,
    this.bailoutTts = _planSlateEnglishBailoutTts,
    this.requiredGas = 'Required',
    this.usableGas = 'Usable',
    this.bailoutInsufficient = 'Bailout gas insufficient for the worst case',
    this.bailoutSchedule = 'Schedule from the worst case',
    this.decoZoneFrom = _planSlateEnglishDecoZoneFrom,
    this.issueText,
    this.setpointFlag,
    this.ppO2 = 'ppO2',
    this.end = 'END',
    this.cylinderName = 'Name',
    this.cylinderRole = 'Role',
    this.cylinderSize = 'Size',
    this.mean = 'mean',
    this.planLabel = 'Plan',
    this.reserve = 'Reserve',
    this.pressure = 'Pressure used',
    this.warning = 'Warning',
    this.cylinderStart = 'Start',
    this.cylinderUsed = 'Used',
    this.cylinderEnd = 'End',
  });
}

/// An effective planner value printed on the slate. Values are resolved
/// before the PDF service is called, so the slate never labels a value as a
/// default or an override.
class PlanSlateSetting {
  final String label;
  final String value;

  const PlanSlateSetting(this.label, this.value);
}

/// Notes that apply to this cylinder in this scenario. Empty limits don't
/// occupy a column, but a missing input is still an actionable note.
({bool problemSolving, bool turn, bool minGas}) planSlateGasNotes(
  PlanTankUsage u,
) => (
  problemSolving: u.problemSolvingLiters > 0,
  turn: u.turnPressureBar != null || u.turnPressureGap != null,
  minGas: u.minGasBar != null || u.minGasGap != null,
);

/// Visual treatment of the planner's PDF export.
enum PlanSlatePdfFormat { printable, graphic }

/// A point in the planned depth profile, in seconds and metres.
class PlanSlateProfilePoint {
  final double timeSeconds;
  final double depthMeters;

  const PlanSlateProfilePoint(this.timeSeconds, this.depthMeters);
}

/// [gas]'s English name, for a slate built without the app's language.
String planSlateEnglishGasName(GasMix gas) => gas.name;

String _planSlateEnglishProblemSolvingReading(String reading) =>
    'problem solving: $reading';

String _planSlateEnglishTts(String minutes) => 'TTS $minutes';

String _planSlateEnglishTankRoleName(TankRole role, bool alsoBailout) {
  final name = role == TankRole.oxygenSupply ? 'O2 Supply' : role.displayName;
  return alsoBailout ? '$name / Bailout' : name;
}

String _planSlateEnglishBailoutTts(String minutes) => "Bailout TTS $minutes'";

String _planSlateEnglishDecoZoneFrom(String depth) => 'Deco zone from $depth';

String planSlatePdfSafeMinuteMarks(String value) => value.replaceAll('′', "'");

/// The embedded PDF fonts do not consistently contain the Unicode subscript
/// used by the app's localized oxygen role, so keep this one safety-critical
/// cylinder label ASCII-readable in exported slates.
String planSlateTankRoleName(
  TankRole role, [
  PlanSlateLabels? labels,
  bool alsoBailout = false,
]) => (labels?.tankRoleName ?? _planSlateEnglishTankRoleName)(
  role,
  alsoBailout,
).replaceAll('₂', '2');

/// One Turn or Min gas cell of the slate's gas table: the figure where the
/// engine computed it, the missing input on a back gas it could not compute
/// for (#3603), and a dash on a cylinder the figure does not apply to.
String planSlateGasLimitCell(
  double? bar,
  PlanGasLimitGap? gap,
  UnitFormatter units,
  PlanSlateLabels labels,
) {
  if (bar != null) return units.formatPressure(bar, decimals: 0);
  return switch (gap) {
    PlanGasLimitGap.noTurnRule => labels.noTurnRule,
    PlanGasLimitGap.noStartPressure => labels.noStartPressure,
    PlanGasLimitGap.noVolume => labels.noVolume,
    null => '--',
  };
}

/// One Problem solving cell of the slate's gas table: the gas held back for
/// problem-solving time, in the diver's volume unit, and a dash on a
/// cylinder that holds none (#4475).
String planSlateProblemSolvingCell(double liters, UnitFormatter units) =>
    liters > 0 ? units.formatVolume(liters) : '--';

/// A gas gap takes precedence over any calculated ascent time.
String planSlateBailoutLine(
  BailoutOutcome bailout,
  UnitFormatter units,
  PlanSlateLabels labels,
) {
  if (bailout.gasGap case final gap?) {
    return labels.noEligibleBailoutGas(
      units.formatDepthCeil(gap.depthMeters, decimals: 0),
      units.formatDepthFloor(gap.deepestModMeters, decimals: 0),
    );
  }
  return labels.tts(labels.minutes('${bailoutScheduleMinutes(bailout).tts}'));
}

/// The bailout gas summary shown immediately before its schedule. Keep the
/// deco-zone entry and gas figures together so the table starts higher on the
/// page (#6047). The gradient factors lead it: the pair the ascent was
/// computed at need not be the plan's in the slate's header (#5924).
String planSlateBailoutGasSummary(
  BailoutOutcome bailout,
  UnitFormatter units,
  PlanSlateLabels labels,
) {
  return [
    if (bailout.gradientFactors case final gf?) 'GF ${gf.low}/${gf.high}',
    if (bailout.decoZoneEntryMeters case final depth?)
      labels.decoZoneFrom(units.formatDepth(depth, decimals: 0)),
    '${labels.requiredGas} ${units.formatVolume(bailout.worstCase.litersRequired)}',
    '${labels.usableGas} ${units.formatVolume(bailout.usableLiters)}',
  ].join('  ·  ');
}

/// The date follows the diver's preference (#964). RT and CNS are the
/// abbreviations printed on dive computers and deco tables.
({String subtitle, List<(String, String)> metrics}) planSlateHeader(
  domain.DivePlan plan,
  PlanOutcome outcome,
  UnitFormatter units,
  PlanSlateLabels labels, {
  required int gfLow,
  required int gfHigh,
  double? meanDepth,
}) {
  final times = planScheduleMinutes(outcome);
  return (
    subtitle:
        '${units.formatDate(plan.updatedAt)}  |  ${plan.mode.name.toUpperCase()}  |  GF $gfLow/$gfHigh',
    metrics: [
      (labels.maxPrefix, units.formatDepth(outcome.maxDepth)),
      if (meanDepth != null) (labels.mean, units.formatDepth(meanDepth)),
      ('RT', labels.minutes('${times.runtime}')),
      ('TTS', labels.minutes('${times.tts}')),
      ('CNS', '${outcome.cnsEnd.toStringAsFixed(0)}%'),
    ],
  );
}

/// One line of the slate's runtime table, in column order: depth, duration,
/// runtime, gas, inspired ppO2 and END. Both styles draw the segment icon separately.
List<String> planSlateRuntimeCells(
  ScheduleLine line,
  UnitFormatter units, {
  String Function(GasMix gas) gasName = planSlateEnglishGasName,
}) => [
  units.formatDepth(line.row.depthMeters, decimals: 0),
  line.durationLabel(),
  '${line.runtimeMinutes}',
  gasName(GasMix(o2: line.row.gasFO2 * 100.0, he: line.row.gasFHe * 100.0)),
  line.row.ppO2.toStringAsFixed(2),
  units.formatDepth(line.row.endMeters, decimals: 0),
];

/// One row of the slate's notes table (#3533), in column order: runtime,
/// depth, then the tag with the description after it.
List<String> planSlateAnnotationCells(
  PlanAnnotation annotation,
  UnitFormatter units,
) => [
  formatPlanRuntime(annotation.runtimeSeconds),
  units.formatDepth(annotation.depthMeters, decimals: 0),
  annotation.description.isEmpty
      ? annotation.tag
      : '${annotation.tag}: ${annotation.description}',
];

/// Renders a plan as a high-contrast printable dive slate: runtime table,
/// gas plan, contingency tables, bailout summary, and range table. Pure
/// consumer of engine outputs — no deco math of its own.
class PlanSlatePdfService {
  const PlanSlatePdfService();

  Future<List<int>> buildSlate({
    required domain.DivePlan plan,
    required PlanOutcome outcome,
    required List<DeviationOutcome> deviations,
    required List<LostGasOutcome> lostGas,
    required RangeTable? rangeTable,
    required BailoutOutcome? bailout,
    required UnitFormatter units,
    required PlanSlateLabels labels,
    required double deviationDepthDelta,
    required int deviationTimeMinutes,
    required int gfLow,
    required int gfHigh,
    List<PlanSlateProfilePoint> profile = const [],
    List<PlanScheduleRow> schedule = const [],
    List<PlanSlateSetting> settings = const [],
    PlanSlatePdfFormat format = PlanSlatePdfFormat.printable,
    PdfLocalization? localization,
  }) async {
    // [labels] arrive localized; [localization] picks the fonts and text
    // direction for that language (#2252). Null is English.
    final loc = localization ?? PdfLocalization.english();
    await PdfFonts.instance.initialize();
    final theme = await PdfFonts.instance.themeFor(loc);
    // Measure with the actual fonts, translated labels and all trailing
    // sections. Only serialize the winner. On ties prefer fewer columns.
    pw.Document render(int columns) {
      final pdf = pw.Document(theme: theme);
      final graphic = format == PlanSlatePdfFormat.graphic;
      final layout = _SlateLayout(units, labels, printable: !graphic);
      pdf.addPage(
        pw.MultiPage(
          // The offline downloader returns regular Helvetica even for bold.
          theme:
              theme.defaultTextStyle.fontBold?.font == pw.Type1Fonts.helvetica
              ? theme.copyWith(
                  defaultTextStyle: pw.TextStyle(
                    fontBold: pw.Font.helveticaBold(),
                  ),
                )
              : null,
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(22),
          header: (context) => context.pageNumber == 1
              ? pw.SizedBox(height: 0)
              : layout.title(plan.name, detail: layout.totals(outcome)),
          footer: layout.footer,
          textDirection: loc.textDirection,
          build: (context) => [
            layout.header(
              plan,
              outcome,
              gfLow,
              gfHigh,
              profile.length > 1 ? _meanDepth(profile) : null,
            ),
            if (profile.length > 1) ...[
              pw.SizedBox(height: 6),
              _profileChart(profile, units, schedule, graphic: graphic),
            ],
            if (plan.tanks.isNotEmpty) ...[
              pw.SizedBox(height: 5),
              layout.cylinders(
                plan,
                outcome,
                bailout?.gasGap == null ? bailout : null,
              ),
            ],
            ...layout.schedules(outcome, bailout),
            ...layout.alternatives(
              columns: columns,
              deviations: slateDeviations(
                plan,
                outcome,
                deviations,
                deviationDepthDelta,
                deviationTimeMinutes,
              ),
              lostGas: lostGas,
              name: (d) => _deviationLabel(
                d,
                deviationDepthDelta,
                deviationTimeMinutes,
                units,
                labels,
              ),
              range: rangeTable,
              settings: settings,
              beforeSettings: [
                if (plan.annotations.isNotEmpty) ...[
                  layout.title(labels.notes),
                  _annotationTable(
                    plan.annotations,
                    units,
                    labels,
                    graphic: graphic,
                  ),
                ],
                if (outcome.overhead case final overhead?)
                  if (labels.overhead case final strings?) ...[
                    layout.title(strings.team),
                    ...planSlateOverheadSection(
                      overhead,
                      units,
                      strings,
                      issues: outcome.issues,
                      monochrome: !graphic,
                    ),
                  ],
              ],
            ),
          ],
        ),
      );

      return pdf;
    }

    // Very long configurations already flow in bounded chunks.
    if (settings.isEmpty || settings.length > 42) return render(2).save();
    if (settings.length == 1) return render(1).save();
    var best = render(1);
    for (
      var columns = 2;
      columns <= 3 && best.document.pdfPageList.pages.length > 1;
      columns++
    ) {
      final candidate = render(columns);
      if (candidate.document.pdfPageList.pages.length <
          best.document.pdfPageList.pages.length) {
        best = candidate;
      }
    }
    return best.save();
  }

  String _deviationLabel(
    DeviationOutcome deviation,
    double deviationDepthDelta,
    int deviationTimeMinutes,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    final depth = '+${units.formatDepth(deviationDepthDelta, decimals: 0)}';
    final time = '+${labels.minutes('$deviationTimeMinutes')}';
    return switch (deviation.key) {
      'deeper' => depth,
      'longer' => time,
      _ => '$depth $time',
    };
  }

  pw.Widget _profileChart(
    List<PlanSlateProfilePoint> profile,
    UnitFormatter units,
    List<PlanScheduleRow> schedule, {
    required bool graphic,
  }) {
    final width = PdfPageFormat.a4.width - 44;
    const height = 84.0, left = 31.0, right = 12.0, top = 5.0, bottom = 17.0;
    final maxTime = profile.fold<double>(
      0,
      (max, point) => point.timeSeconds > max ? point.timeSeconds : max,
    );
    final maxDepth = profile.fold<double>(
      0,
      (max, point) => point.depthMeters > max ? point.depthMeters : max,
    );
    final paddedMaxTime = maxTime > 0 ? maxTime * 1.05 : 600.0;
    final paddedMaxDepth = maxDepth > 0 ? maxDepth * 1.1 : 10.0;
    final chartWidth = width - left - right;
    const chartHeight = height - top - bottom;
    final depthUnitScale = units.convertDepth(1);
    final depthStep =
        planSlateDepthStep(
          paddedMaxDepth * depthUnitScale,
          plotHeight: chartHeight,
        ) /
        depthUnitScale;
    final timeStep = planSlateNiceInterval(paddedMaxTime / 60) * 60;
    double x(double seconds) => left + chartWidth * seconds / paddedMaxTime;
    // Match PlanChartGeometry: the surface is at the top and depth increases
    // down the page.
    double plotY(double depth) => top + chartHeight * depth / paddedMaxDepth;
    // PdfGraphics has its origin at the bottom-left; the overlay widgets use
    // the top-left origin used by the UI chart.
    double canvasY(double depth) => height - plotY(depth);
    final meanDepth = _meanDepth(profile);
    final plotRight = width - right;
    const plotBottom = height - bottom;
    const textStyle = pw.TextStyle(fontSize: 7, color: PdfColors.grey700);

    // Keep adjacent short stops readable without covering the ascent line.
    final wantedLabels = <PlanSlateLabelSpot>[];
    for (final line in scheduleLines(schedule)) {
      if (line.row.kind != PlanScheduleRowKind.stop) continue;
      final label =
          '${units.formatDepth(line.row.depthMeters, decimals: 0)} · '
          '${line.durationLabel("'")}';
      final wideStop =
          x(line.row.runtimeSeconds.toDouble()) -
              x(line.row.startRuntimeSeconds.toDouble()) >
          60;
      final xPos =
          (x(
                    (wideStop
                            ? line.row.startRuntimeSeconds
                            : line.row.runtimeSeconds)
                        .toDouble(),
                  ) +
                  2)
              .clamp(left, plotRight - planSlateLabelWidth(label))
              .toDouble();
      final y = plotY(line.row.depthMeters);
      final yPos = y + (wideStop && (graphic || y >= top + 12) ? -12 : 2);
      wantedLabels.add((label: label, x: xPos, y: yPos));
    }
    final stopLabels = placePlanSlateStopLabels(
      wantedLabels,
      top: top,
      bottom: plotBottom,
    );
    return pw.SizedBox(
      width: width,
      height: height,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: PdfPoint(width, height),
            painter: (canvas, size) {
              canvas
                ..setStrokeColor(PdfColors.grey300)
                ..setLineWidth(0.55);
              for (
                var depth = depthStep;
                depth < paddedMaxDepth;
                depth += depthStep
              ) {
                final yy = canvasY(depth);
                canvas
                  ..moveTo(left, yy)
                  ..lineTo(plotRight, yy)
                  ..strokePath();
              }
              for (
                var seconds = timeStep;
                seconds < paddedMaxTime;
                seconds += timeStep
              ) {
                final xx = x(seconds);
                canvas
                  ..moveTo(xx, canvasY(0))
                  ..lineTo(xx, canvasY(paddedMaxDepth))
                  ..strokePath();
              }

              if (graphic) {
                final fill = canvas
                  ..setFillColor(PdfColor.fromHex('#DDEBFF'))
                  ..moveTo(x(profile.first.timeSeconds), canvasY(0));
                for (final point in profile) {
                  fill.lineTo(x(point.timeSeconds), canvasY(point.depthMeters));
                }
                fill
                  ..lineTo(x(profile.last.timeSeconds), canvasY(0))
                  ..closePath()
                  ..fillPath();
              }

              if (meanDepth > 0) {
                canvas
                  ..setStrokeColor(PdfColors.grey500)
                  ..setLineWidth(0.8)
                  ..setLineDashPattern([6, 4])
                  ..moveTo(left, canvasY(meanDepth))
                  ..lineTo(plotRight, canvasY(meanDepth))
                  ..strokePath()
                  ..setLineDashPattern();
              }

              canvas
                ..setStrokeColor(graphic ? _SlateLayout.blue : PdfColors.black)
                ..setLineWidth(graphic ? 2.4 : 1.2)
                ..moveTo(
                  x(profile.first.timeSeconds),
                  canvasY(profile.first.depthMeters),
                );
              for (final point in profile.skip(1)) {
                canvas.lineTo(x(point.timeSeconds), canvasY(point.depthMeters));
              }
              canvas.strokePath();
            },
          ),
          pw.Positioned(
            left: 14,
            top: top - 3,
            child: pw.Text(units.formatDepth(0, decimals: 0), style: textStyle),
          ),
          for (
            var depth = depthStep;
            depth < paddedMaxDepth;
            depth += depthStep
          )
            pw.Positioned(
              left: 0,
              top: plotY(depth) - 4,
              child: pw.SizedBox(
                width: left - 7,
                child: pw.Text(
                  units.formatDepth(depth, decimals: 0),
                  textAlign: pw.TextAlign.right,
                  style: textStyle,
                ),
              ),
            ),
          pw.Positioned(
            left: left - 8,
            top: plotBottom + 4,
            child: pw.Text('0', style: textStyle),
          ),
          for (
            var seconds = timeStep;
            seconds < paddedMaxTime;
            seconds += timeStep
          )
            pw.Positioned(
              left: x(seconds) - 8,
              top: plotBottom + 4,
              child: pw.SizedBox(
                width: 16,
                child: pw.Text(
                  (seconds / 60).round().toString(),
                  textAlign: pw.TextAlign.center,
                  style: textStyle,
                ),
              ),
            ),
          pw.Positioned(
            right: 0,
            top: plotBottom + 4,
            child: pw.Text('min', style: textStyle),
          ),
          for (final (:label, :x, :y) in stopLabels)
            pw.Positioned(
              left: x,
              top: y,
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 2,
                  vertical: 1,
                ),
                color: graphic ? PdfColors.white : null,
                child: pw.Text(
                  label,
                  style: pw.TextStyle(
                    fontSize: 7.5,
                    fontWeight: graphic ? null : pw.FontWeight.bold,
                    color: graphic ? PdfColors.grey700 : PdfColors.black,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static double _meanDepth(List<PlanSlateProfilePoint> profile) {
    if (profile.length < 2) return 0;
    var weightedDepth = 0.0;
    var duration = 0.0;
    for (var i = 1; i < profile.length; i++) {
      final segmentDuration =
          profile[i].timeSeconds - profile[i - 1].timeSeconds;
      if (segmentDuration <= 0) continue;
      weightedDepth +=
          segmentDuration *
          (profile[i - 1].depthMeters + profile[i].depthMeters) /
          2;
      duration += segmentDuration;
    }
    return duration == 0 ? 0 : weightedDepth / duration;
  }

  pw.Widget _annotationTable(
    List<PlanAnnotation> annotations,
    UnitFormatter units,
    PlanSlateLabels labels, {
    required bool graphic,
  }) {
    pw.Widget cell(String text, {bool header = false}) => pw.Container(
      color: graphic && header ? PdfColor.fromHex('#1565C0') : null,
      padding: pw.EdgeInsets.symmetric(
        horizontal: graphic ? 4 : 2,
        vertical: 1,
      ),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: graphic ? 8.5 : 7.5,
          fontWeight: header ? pw.FontWeight.bold : null,
          color: graphic && header ? PdfColors.white : null,
        ),
      ),
    );

    return pw.Table(
      border: pw.TableBorder.all(width: 0.4),
      // Runtime and depth keep the width of their own text and the note wraps
      // in what is left. Sized by its text too, one long note would squeeze
      // the other two columns until their figures broke across lines.
      columnWidths: const {2: pw.FlexColumnWidth()},
      children: [
        pw.TableRow(
          children: [
            cell(labels.runtime, header: true),
            cell(labels.depth, header: true),
            cell(labels.note, header: true),
          ],
        ),
        for (final annotation in annotations)
          pw.TableRow(
            children: [
              for (final text in planSlateAnnotationCells(annotation, units))
                cell(text),
            ],
          ),
      ],
    );
  }
}
