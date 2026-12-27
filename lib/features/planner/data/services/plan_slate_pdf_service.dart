import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/services/pdf_templates/pdf_fonts.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/contingency_service.dart';
import 'package:submersion/features/planner/domain/services/range_table_service.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';

/// Localized strings the slate needs (assembled from context.l10n at the
/// call site so the service stays context-free).
class PlanSlateLabels {
  final String runtimeTable;
  final String gasPlan;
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
  final String profile;
  final String cylinders;
  final String plannerSettings;

  /// A gas's name in the slate's language (issue #5744): air translates,
  /// mix designations do not. Defaults to the English [GasMix.name].
  final String Function(GasMix gas) gasName;
  final String Function(TankRole role, bool alsoBailout) tankRoleName;
  final Map<String, String> settingLabels;

  /// Reading labels matching the planner's per-cylinder gas rows.
  final String Function(String reading) usedReading;
  final String Function(String reading) endReading;
  final String Function(String reading) problemSolvingReading;
  final String Function(String minutes, String depth) bailoutWorstCase;
  final String Function(String minutes) bailoutTts;
  final String Function(String liters) bailoutRequired;
  final String Function(String usable, String total) bailoutUsableOfTotal;
  final String bailoutInsufficient;
  final String bailoutSchedule;
  final String Function(String depth) decoZoneFrom;
  final String ppO2;
  final String end;
  final String cylinderName, cylinderRole, cylinderSize, mean;
  final String cylinderStart;
  final String cylinderUsed;
  final String cylinderEnd;

  const PlanSlateLabels({
    required this.runtimeTable,
    required this.gasPlan,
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
    this.profile = 'Profile',
    this.cylinders = 'Cylinders',
    this.plannerSettings = 'Planner settings',
    this.overhead,
    this.gasName = planSlateEnglishGasName,
    this.tankRoleName = _planSlateEnglishTankRoleName,
    this.settingLabels = const {},
    this.usedReading = _planSlateEnglishUsedReading,
    this.endReading = _planSlateEnglishEndReading,
    this.problemSolvingReading = _planSlateEnglishProblemSolvingReading,
    this.bailoutWorstCase = _planSlateEnglishBailoutWorstCase,
    this.bailoutTts = _planSlateEnglishBailoutTts,
    this.bailoutRequired = _planSlateEnglishBailoutRequired,
    this.bailoutUsableOfTotal = _planSlateEnglishBailoutUsableOfTotal,
    this.bailoutInsufficient = 'Bailout gas insufficient for the worst case',
    this.bailoutSchedule = 'Schedule from the worst case',
    this.decoZoneFrom = _planSlateEnglishDecoZoneFrom,
    this.ppO2 = 'PO2',
    this.end = 'END',
    this.cylinderName = 'Name',
    this.cylinderRole = 'Role',
    this.cylinderSize = 'Size',
    this.mean = 'mean',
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

class PlanSlateGasTableColumns {
  final bool problemSolving;
  final bool turn;
  final bool minGas;

  const PlanSlateGasTableColumns({
    required this.problemSolving,
    required this.turn,
    required this.minGas,
  });
}

PlanSlateGasTableColumns planSlateGasTableColumns(
  Iterable<PlanTankUsage> usages,
) => PlanSlateGasTableColumns(
  problemSolving: usages.any((usage) => usage.problemSolvingLiters > 0),
  turn: usages.any(
    (usage) => usage.turnPressureBar != null || usage.turnPressureGap != null,
  ),
  minGas: usages.any(
    (usage) => usage.minGasBar != null || usage.minGasGap != null,
  ),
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

String _planSlateEnglishUsedReading(String reading) => 'used: $reading';

String _planSlateEnglishEndReading(String reading) => 'end: $reading';

String _planSlateEnglishProblemSolvingReading(String reading) =>
    'problem solving: $reading';

String _planSlateEnglishTts(String minutes) => 'TTS $minutes';

String _planSlateEnglishTankRoleName(TankRole role, bool alsoBailout) {
  final name = role == TankRole.oxygenSupply ? 'O2 Supply' : role.displayName;
  return alsoBailout ? '$name / Bailout' : name;
}

String _planSlateEnglishBailoutWorstCase(String minutes, String depth) =>
    'Worst case at $minutes · $depth';

String _planSlateEnglishBailoutTts(String minutes) => "Bailout TTS $minutes'";

String _planSlateEnglishBailoutRequired(String liters) => 'Required $liters';

String _planSlateEnglishBailoutUsableOfTotal(String usable, String total) =>
    'Usable $usable (total $total)';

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
    liters > 0 ? units.convertVolume(liters).toStringAsFixed(0) : '--';

/// The slate's bailout section: the worst case's time and gas, or, when no
/// carried gas reaches the plan, that instead of an ascent nothing can make
/// (#3961). The depth rounds up and the MOD down, as the app's own words do.
///
/// Top-level so tests can assert the rendered string directly, as
/// [planSlateHeaderLine] explains.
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
  final worst = bailout.worstCase;
  return 'TTS ${labels.minutes('${bailoutScheduleMinutes(bailout).tts}')} @ ${units.formatDepth(worst.depthMeters)} '
      '(${units.formatVolume(worst.litersRequired)} / '
      // Usable: what the reserve leaves to breathe (#5425).
      '${units.formatVolume(bailout.usableLiters)})';
}

/// The slate's header line: plan date, mode, gradient factors, and the
/// headline outcome numbers.
///
/// Top-level so tests can assert the rendered string directly. The slate
/// embeds a TrueType font, so its glyph-indexed text cannot be read back out
/// of the saved PDF the way the Helvetica-based logbook templates can.
///
/// GF, RT and CNS stay as they are in every language: they are the
/// abbreviations printed on dive computers and deco tables.
String planSlateHeaderLine(
  domain.DivePlan plan,
  PlanOutcome outcome,
  UnitFormatter units,
  PlanSlateLabels labels, {
  required int gfLow,
  required int gfHigh,
}) =>
    // The date follows the diver's DateFormatPreference: a slate is printed
    // and read at the dive site, not parsed by another program (#964).
    '${units.formatDate(plan.updatedAt)}   ${plan.mode.name.toUpperCase()}   '
    'GF $gfLow/$gfHigh   '
    '${labels.maxPrefix} ${units.formatDepth(outcome.maxDepth)}   '
    'RT ${labels.minutes('${planScheduleMinutes(outcome).runtime}')}   '
    '${labels.tts(labels.minutes('${planScheduleMinutes(outcome).tts}'))}   '
    'CNS ${outcome.cnsEnd.toStringAsFixed(0)}%';

/// One line of the slate's runtime table, in column order: depth, duration,
/// runtime, gas. Top-level for the reason [planSlateHeaderLine] gives.
List<String> planSlateRuntimeCells(
  ScheduleLine line,
  UnitFormatter units, {
  String Function(GasMix gas) gasName = planSlateEnglishGasName,
}) => [
  '${PlanSlatePdfService._pdfGlyph(line.row.kind)} '
      '${units.formatDepth(line.row.depthMeters, decimals: 0)}',
  line.durationLabel(),
  '${line.runtimeMinutes}',
  gasName(GasMix(o2: line.row.gasFO2 * 100.0, he: line.row.gasFHe * 100.0)),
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
    final pdf = pw.Document(theme: await PdfFonts.instance.themeFor(loc));
    final graphic = format == PlanSlatePdfFormat.graphic;
    final pairRange =
        plan.annotations.isEmpty && rangeTable != null && !rangeTable.isEmpty;

    pw.Widget section(String title, pw.Widget body) => _section(title, body);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        textDirection: loc.textDirection,
        build: (context) => [
          if (!graphic)
            ..._printableContent(
              plan: plan,
              outcome: outcome,
              deviations: deviations,
              lostGas: lostGas,
              rangeTable: rangeTable,
              bailout: bailout,
              units: units,
              labels: labels,
              deviationDepthDelta: deviationDepthDelta,
              deviationTimeMinutes: deviationTimeMinutes,
              gfLow: gfLow,
              gfHigh: gfHigh,
              profile: profile,
              schedule: schedule,
              settings: settings,
            ),
          if (graphic) ...[
            _header(
              plan,
              outcome,
              units,
              labels,
              gfLow: gfLow,
              gfHigh: gfHigh,
              graphic: graphic,
            ),
            pw.SizedBox(height: 10),
            if (profile.length > 1) ...[
              section(
                labels.profile,
                _profileChart(profile, units, schedule, labels),
              ),
              pw.SizedBox(height: 6),
            ],
            _graphicSectionPair(
              labels.cylinders,
              _graphicCylinderCards(plan, outcome, units, labels),
              labels.gasPlan,
              _graphicGasConsumption(plan, outcome, units, labels),
            ),
            pw.SizedBox(height: 6),
            if (plan.annotations.isNotEmpty)
              _graphicSectionPair(
                labels.runtimeTable,
                _runtimeTable(outcome, units, labels, graphic: graphic),
                labels.notes,
                _annotationTable(
                  plan.annotations,
                  units,
                  labels,
                  graphic: graphic,
                ),
              )
            else if (pairRange)
              _graphicSectionPair(
                labels.runtimeTable,
                _runtimeTable(outcome, units, labels, graphic: true),
                labels.rangeTableTts,
                _rangeGrid(rangeTable, units, labels, graphic: true),
              )
            else
              section(
                labels.runtimeTable,
                _runtimeTable(outcome, units, labels, graphic: graphic),
              ),
            if (outcome.overhead case final overhead?)
              if (labels.overhead case final overheadLabels?) ...[
                pw.SizedBox(height: 6),
                section(
                  overheadLabels.team,
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: planSlateOverheadSection(
                      overhead,
                      units,
                      overheadLabels,
                      issues: outcome.issues,
                    ),
                  ),
                ),
              ],
            if (bailout != null) ...[
              pw.SizedBox(height: 6),
              pw.Inseparable(
                child: section(
                  labels.bailout,
                  _graphicBailoutSection(bailout, units, labels),
                ),
              ),
            ],
            if (deviations.isNotEmpty || lostGas.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              section(
                labels.contingencies,
                _graphicContingencies(
                  deviations,
                  lostGas,
                  units,
                  labels,
                  deviationDepthDelta: deviationDepthDelta,
                  deviationTimeMinutes: deviationTimeMinutes,
                ),
              ),
            ],
            if (!pairRange &&
                rangeTable != null &&
                !rangeTable.isEmpty &&
                settings.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              _graphicSectionPair(
                labels.rangeTableTts,
                _rangeGrid(rangeTable, units, labels, graphic: graphic),
                labels.plannerSettings,
                _settingsTable(settings, graphic: graphic),
              ),
            ] else if (!pairRange &&
                rangeTable != null &&
                !rangeTable.isEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Inseparable(
                child: section(
                  labels.rangeTableTts,
                  _rangeGrid(rangeTable, units, labels, graphic: graphic),
                ),
              ),
            ] else if (settings.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              section(
                labels.plannerSettings,
                _splitSettings(settings, graphic: true),
              ),
            ],
          ],
        ],
      ),
    );

    return pdf.save();
  }

  List<pw.Widget> _printableContent({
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
    required List<PlanSlateProfilePoint> profile,
    required List<PlanScheduleRow> schedule,
    required List<PlanSlateSetting> settings,
  }) {
    final contingencySections = <pw.Widget>[
      for (final deviation in deviations)
        _printableSection(
          _deviationLabel(
            deviation,
            deviationDepthDelta,
            deviationTimeMinutes,
            units,
            labels,
          ),
          _runtimeTable(deviation.outcome, units, labels, graphic: false),
        ),
      for (final lost in lostGas)
        _printableSection(
          '${labels.lostGasLabel(labels.gasName(lost.tank.gasMix))} · '
          '${labels.tts(labels.minutes('${planScheduleMinutes(lost.outcome).tts}'))}',
          _runtimeTable(lost.outcome, units, labels, graphic: false),
        ),
    ];
    final contingencyRow = pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: _printableRow(contingencySections),
    );

    return [
      _header(
        plan,
        outcome,
        units,
        labels,
        gfLow: gfLow,
        gfHigh: gfHigh,
        graphic: false,
      ),
      pw.SizedBox(height: 5),
      if (profile.length > 1) ...[
        _sectionTitle(labels.profile),
        _profileChart(profile, units, schedule, labels),
        pw.SizedBox(height: 5),
      ],
      if (bailout != null) ...[
        _printablePair(
          _printableSection(
            labels.cylinders,
            _cylinderTable(plan, outcome, units, labels),
          ),
          _printableSection(
            labels.bailout,
            pw.Text(
              planSlateBailoutLine(bailout, units, labels),
              style: const pw.TextStyle(fontSize: 8),
            ),
          ),
        ),
      ] else ...[
        _sectionTitle(labels.cylinders),
        _cylinderTable(plan, outcome, units, labels),
      ],
      pw.SizedBox(height: 5),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 3,
            child: _printableSection(
              labels.runtimeTable,
              _runtimeTable(outcome, units, labels, graphic: false),
            ),
          ),
          pw.Expanded(
            flex: bailout == null ? 5 : 3,
            child: _printableSection(
              labels.gasPlan,
              _gasTable(plan, outcome, units, labels),
            ),
          ),
          if (rangeTable != null && !rangeTable.isEmpty)
            pw.Expanded(
              flex: 5,
              child: _printableSection(
                labels.rangeTableTts,
                _rangeGrid(rangeTable, units, labels, graphic: false),
              ),
            ),
        ],
      ),
      if (plan.annotations.isNotEmpty) ...[
        pw.SizedBox(height: 5),
        _sectionTitle(labels.notes),
        _annotationTable(plan.annotations, units, labels, graphic: false),
      ],
      if (outcome.overhead case final overhead?)
        if (labels.overhead case final overheadLabels?) ...[
          pw.SizedBox(height: 5),
          _sectionTitle(overheadLabels.team),
          ...planSlateOverheadSection(
            overhead,
            units,
            overheadLabels,
            issues: outcome.issues,
          ),
        ],
      if (contingencySections.isNotEmpty) ...[
        pw.SizedBox(height: 5),
        _sectionTitle(labels.contingencies),
        contingencyRow,
      ],
      if (settings.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        _sectionTitle(labels.plannerSettings),
        _splitSettings(settings, graphic: false),
      ],
    ];
  }

  pw.Widget _printableSection(String title, pw.Widget body) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [_sectionTitle(title), body],
  );

  pw.Widget _printablePair(pw.Widget left, pw.Widget right) =>
      _printableRow([left, right]);

  pw.Widget _printableRow(List<pw.Widget> columns) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < columns.length; i++) ...[
        if (i > 0) pw.SizedBox(width: 12),
        pw.Flexible(fit: pw.FlexFit.loose, child: columns[i]),
      ],
    ],
  );

  pw.Widget _graphicCylinderCards(
    domain.DivePlan plan,
    PlanOutcome outcome,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    final roles = const TankRoleResolver().rolesFor(plan);
    final usageByTank = {
      for (final usage in outcome.tankUsages) usage.tankId: usage,
    };

    return pw.Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final tank in plan.tanks)
          pw.Container(
            width: 251,
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              border: pw.Border.all(color: PdfColor.fromHex('#D5E3F0')),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _cylinderGauge(usageByTank[tank.id]),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        tank.name ?? labels.gasName(tank.gasMix),
                        style: const pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        '${planSlateTankRoleName(roles[tank.id] ?? tank.role, labels, isBailoutDiluentOn(plan, tank))} · '
                        '${labels.gasName(tank.gasMix)}',
                        style: const pw.TextStyle(
                          fontSize: 8,
                          color: PdfColors.grey700,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      _graphicCylinderStat(
                        labels.cylinderStart,
                        units.formatPressure(tank.startPressure),
                      ),
                      _graphicCylinderStat(
                        labels.cylinderUsed,
                        usageByTank[tank.id] == null
                            ? '--'
                            : units.formatPressure(
                                usageByTank[tank.id]!.usedPressure,
                              ),
                      ),
                      _graphicCylinderStat(
                        labels.cylinderEnd,
                        usageByTank[tank.id] == null
                            ? '--'
                            : units.formatPressure(
                                usageByTank[tank.id]!.remainingPressure,
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  pw.Widget _graphicCylinderStat(String label, String value) => pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(
        label,
        style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
      ),
      pw.Text(value, style: const pw.TextStyle(fontSize: 8)),
    ],
  );

  pw.Widget _cylinderGauge(PlanTankUsage? usage) {
    final start = usage?.startPressure;
    final remaining = usage?.remainingPressure;
    final fraction = start == null || remaining == null || start <= 0
        ? 1.0
        : (remaining / start).clamp(0.0, 1.0);
    final fillColor = usage?.reserveViolation == true
        ? PdfColors.red600
        : PdfColor.fromHex('#1976D2');
    const bodyHeight = 68.0;

    return pw.SizedBox(
      width: 28,
      height: 80,
      child: pw.Column(
        children: [
          pw.Container(
            width: 10,
            height: 5,
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#90A4AE'),
              borderRadius: const pw.BorderRadius.vertical(
                top: pw.Radius.circular(2),
              ),
            ),
          ),
          pw.Container(
            width: 25,
            height: bodyHeight,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColor.fromHex('#78909C')),
              borderRadius: pw.BorderRadius.circular(4),
              color: PdfColor.fromHex('#ECEFF1'),
            ),
            child: pw.Align(
              alignment: pw.Alignment.bottomCenter,
              child: pw.Container(
                width: 25,
                height: bodyHeight * fraction,
                decoration: pw.BoxDecoration(
                  color: fillColor,
                  borderRadius: pw.BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _graphicGasConsumption(
    domain.DivePlan plan,
    PlanOutcome outcome,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    return _graphicGasRows(
      outcome.tankUsages,
      tankFor: (tankId) =>
          plan.tanks.where((tank) => tank.id == tankId).firstOrNull,
      units: units,
      labels: labels,
    );
  }

  pw.Widget _graphicContingencies(
    List<DeviationOutcome> deviations,
    List<LostGasOutcome> lostGas,
    UnitFormatter units,
    PlanSlateLabels labels, {
    required double deviationDepthDelta,
    required int deviationTimeMinutes,
  }) {
    final sections = <pw.Widget>[
      for (final deviation in deviations)
        _graphicContingency(
          _deviationLabel(
            deviation,
            deviationDepthDelta,
            deviationTimeMinutes,
            units,
            labels,
          ),
          deviation.outcome,
          units,
          labels,
        ),
      for (final lost in lostGas)
        _graphicContingency(
          '${labels.lostGasLabel(labels.gasName(lost.tank.gasMix))} · '
          '${labels.tts(labels.minutes('${planScheduleMinutes(lost.outcome).tts}'))}',
          lost.outcome,
          units,
          labels,
        ),
    ];

    return pw.Wrap(spacing: 8, runSpacing: 8, children: sections);
  }

  pw.Widget _graphicContingency(
    String title,
    PlanOutcome outcome,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) => pw.SizedBox(
    width: 166,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _subTitle(title),
        _runtimeTable(outcome, units, labels, graphic: true),
      ],
    ),
  );

  pw.Widget _graphicBailoutSection(
    BailoutOutcome bailout,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    if (bailout.gasGap case final gap?) {
      return pw.Text(
        labels.noEligibleBailoutGas(
          units.formatDepthCeil(gap.depthMeters, decimals: 0),
          units.formatDepthFloor(gap.deepestModMeters, decimals: 0),
        ),
        style: const pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.red900,
        ),
      );
    }

    final minutes = bailoutScheduleMinutes(bailout);
    final worst = bailout.worstCase;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          labels.bailoutWorstCase(
            '${minutes.ascentStart}',
            units.formatDepth(worst.depthMeters, decimals: 0),
          ),
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          labels.bailoutTts('${minutes.tts}'),
          style: const pw.TextStyle(fontSize: 9),
        ),
        if (bailout.decoZoneEntryMeters case final depth?) ...[
          pw.SizedBox(height: 3),
          pw.Text(
            labels.decoZoneFrom(units.formatDepth(depth, decimals: 0)),
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
        pw.SizedBox(height: 5),
        pw.Wrap(
          spacing: 16,
          runSpacing: 2,
          children: [
            pw.Text(
              labels.bailoutRequired(units.formatVolume(worst.litersRequired)),
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: bailout.sufficient ? null : PdfColors.red900,
              ),
            ),
            pw.Text(
              labels.bailoutUsableOfTotal(
                units.formatVolume(bailout.usableLiters),
                units.formatVolume(bailout.availableLiters),
              ),
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ),
        if (!bailout.sufficient) ...[
          pw.SizedBox(height: 4),
          pw.Text(
            labels.bailoutInsufficient,
            style: const pw.TextStyle(
              fontSize: 8,
              color: PdfColors.red900,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
        if (bailout.bailoutTankUsages.isNotEmpty) ...[
          pw.SizedBox(height: 7),
          _graphicGasRows(
            bailout.bailoutTankUsages,
            tankFor: (tankId) => bailout.bailoutTanks
                .where((tank) => tank.id == tankId)
                .firstOrNull,
            units: units,
            labels: labels,
          ),
        ],
        if (bailout.worstCaseRows.isNotEmpty) ...[
          pw.SizedBox(height: 9),
          pw.Text(
            labels.bailoutSchedule,
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 3),
          _graphicBailoutSchedule(bailout.worstCaseRows, units, labels),
        ],
      ],
    );
  }

  pw.Widget _graphicGasRows(
    Iterable<PlanTankUsage> usages, {
    required DiveTank? Function(String tankId) tankFor,
    required UnitFormatter units,
    required PlanSlateLabels labels,
  }) {
    String reading(double? liters, double? bar) {
      final volume = liters == null
          ? '--'
          : '${units.convertVolume(liters).round()}${units.volumeSymbol}';
      final pressure = bar == null
          ? '--'
          : '${units.convertPressure(bar).round()}${units.pressureSymbol}';
      return '$volume/$pressure';
    }

    pw.Widget bar(PlanTankUsage usage) {
      final total = usage.totalLiters;
      final overBudget = total != null && usage.litersUsed > total;
      final filled = overBudget
          ? ((total / usage.litersUsed) * 1000).round().clamp(1, 999)
          : (usage.percentUsed * 10).round().clamp(1, 999);
      final fillColor = usage.reserveViolation
          ? PdfColors.red600
          : PdfColor.fromHex('#1976D2');
      return pw.ClipRRect(
        horizontalRadius: 3,
        verticalRadius: 3,
        child: pw.SizedBox(
          height: 4,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(
                flex: filled,
                child: pw.Container(color: fillColor),
              ),
              pw.Expanded(
                flex: 1000 - filled,
                child: pw.Container(
                  color: overBudget
                      ? PdfColors.red100
                      : PdfColor.fromHex('#E3EDF7'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    List<String> limitParts(PlanTankUsage usage) {
      if (usage.turnPressureGap == PlanGasLimitGap.noStartPressure &&
          usage.minGasGap == PlanGasLimitGap.noStartPressure) {
        return [labels.gasLimitsNoStartPressure];
      }
      return [
        if (usage.turnPressureBar != null)
          '${labels.turnAt}: ${units.formatPressure(usage.turnPressureBar)}'
        else if (usage.turnPressureGap == PlanGasLimitGap.noTurnRule)
          labels.noTurnRule
        else if (usage.turnPressureGap == PlanGasLimitGap.noStartPressure)
          labels.noStartPressure,
        if (usage.minGasBar != null)
          '${labels.minGas}: ${units.formatPressure(usage.minGasBar)}'
        else if (usage.minGasGap == PlanGasLimitGap.noStartPressure)
          labels.noStartPressure
        else if (usage.minGasGap == PlanGasLimitGap.noVolume)
          labels.noVolume,
      ];
    }

    return pw.Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final usage in usages)
          pw.Container(
            width: 251,
            padding: const pw.EdgeInsets.fromLTRB(8, 7, 8, 7),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              border: pw.Border.all(color: PdfColor.fromHex('#D5E3F0')),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  () {
                    final tank = tankFor(usage.tankId);
                    return tank == null
                        ? '--'
                        : (tank.name ?? labels.gasName(tank.gasMix));
                  }(),
                  style: const pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 5),
                bar(usage),
                pw.SizedBox(height: 4),
                pw.Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    pw.Text(
                      labels.usedReading(
                        reading(usage.litersUsed, usage.usedPressure),
                      ),
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                    pw.Text(
                      labels.endReading(
                        reading(usage.remainingLiters, usage.remainingPressure),
                      ),
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                        color: usage.reserveViolation ? PdfColors.red900 : null,
                      ),
                    ),
                    if (usage.problemSolvingLiters > 0)
                      pw.Text(
                        labels.problemSolvingReading(
                          reading(
                            usage.problemSolvingLiters,
                            usage.problemSolvingPressure,
                          ),
                        ),
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                  ],
                ),
                if (limitParts(usage).isNotEmpty) ...[
                  pw.SizedBox(height: 3),
                  pw.Text(
                    limitParts(usage).join(' · '),
                    style: const pw.TextStyle(
                      fontSize: 7,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  pw.Widget _graphicBailoutSchedule(
    List<PlanScheduleRow> rows,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    pw.Widget cell(String text, {bool header = false, int flex = 1}) =>
        pw.Expanded(
          flex: flex,
          child: pw.Text(
            text,
            style: pw.TextStyle(
              fontSize: 7,
              fontWeight: header ? pw.FontWeight.bold : null,
              color: header ? PdfColors.grey700 : null,
            ),
          ),
        );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          children: [
            pw.SizedBox(width: 12),
            cell(labels.depth, header: true),
            cell(labels.duration, header: true),
            cell(labels.runtime, header: true),
            cell(labels.gas, header: true, flex: 2),
            cell(labels.ppO2, header: true),
            cell(labels.end, header: true),
          ],
        ),
        for (final line in scheduleLines(rows))
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              children: [
                pw.SizedBox(
                  width: 12,
                  child: pw.Text(
                    _pdfGlyph(line.row.kind),
                    style: const pw.TextStyle(fontSize: 7),
                  ),
                ),
                cell(units.formatDepth(line.row.depthMeters, decimals: 0)),
                cell(line.durationLabel("'")),
                cell("${line.runtimeMinutes}'"),
                cell(
                  labels.gasName(
                    GasMix(
                      o2: line.row.gasFO2 * 100,
                      he: line.row.gasFHe * 100,
                    ),
                  ),
                  flex: 2,
                ),
                cell(line.row.ppO2.toStringAsFixed(2)),
                cell(units.formatDepth(line.row.endMeters, decimals: 0)),
              ],
            ),
          ),
      ],
    );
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
    final change = switch (deviation.key) {
      'deeper' => depth,
      'longer' => time,
      _ => '$depth $time',
    };
    return '$change · ${labels.tts(labels.minutes('${planScheduleMinutes(deviation.outcome).tts}'))}';
  }

  pw.Widget _header(
    domain.DivePlan plan,
    PlanOutcome outcome,
    UnitFormatter units,
    PlanSlateLabels labels, {
    required int gfLow,
    required int gfHigh,
    required bool graphic,
  }) {
    final headerLine = planSlateHeaderLine(
      plan,
      outcome,
      units,
      labels,
      gfLow: gfLow,
      gfHigh: gfHigh,
    );
    if (graphic) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(14),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromHex('#1565C0'),
          borderRadius: pw.BorderRadius.circular(10),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              plan.name,
              style: const pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              headerLine,
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.white),
            ),
          ],
        ),
      );
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          plan.name,
          style: const pw.TextStyle(
            fontSize: 20,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(headerLine, style: const pw.TextStyle(fontSize: 10)),
        pw.Divider(thickness: 1.2),
      ],
    );
  }

  pw.Widget _section(String title, pw.Widget body) {
    // Keep the heading decorative but let the body flow naturally across
    // pages. Wrapping a long results section in one bordered container makes
    // MultiPage reserve the whole section and leaves a large empty card when
    // the rows continue on the next page.
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(8, 3, 8, 3),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#F4F8FC'),
            border: pw.Border.all(
              color: PdfColor.fromHex('#C9DDF0'),
              width: 0.7,
            ),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Text(
            title.toUpperCase(),
            style: const pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromInt(0xff1565c0),
            ),
          ),
        ),
        pw.SizedBox(height: 6),
        body,
      ],
    );
  }

  pw.Widget _graphicSectionPair(
    String leftTitle,
    pw.Widget leftBody,
    String rightTitle,
    pw.Widget rightBody,
  ) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(child: _section(leftTitle, leftBody)),
      pw.SizedBox(width: 8),
      pw.Expanded(child: _section(rightTitle, rightBody)),
    ],
  );

  pw.Widget _sectionTitle(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Text(
      text.toUpperCase(),
      style: const pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
    ),
  );

  pw.Widget _splitSettings(
    List<PlanSlateSetting> settings, {
    required bool graphic,
  }) {
    final half = (settings.length + 1) ~/ 2;
    return _printableRow([
      _settingsTable(settings.take(half).toList(), graphic: graphic),
      if (settings.length > 1)
        _settingsTable(settings.skip(half).toList(), graphic: graphic),
    ]);
  }

  pw.Widget _settingsTable(
    List<PlanSlateSetting> settings, {
    required bool graphic,
  }) {
    pw.Widget cell(String text) => pw.Container(
      color: graphic ? PdfColors.white : null,
      padding: pw.EdgeInsets.symmetric(
        horizontal: graphic ? 4 : 2,
        vertical: 1,
      ),
      child: pw.Text(text, style: pw.TextStyle(fontSize: graphic ? 8.5 : 7.5)),
    );

    return pw.Table(
      border: pw.TableBorder.all(width: 0.4),
      tableWidth: pw.TableWidth.min,
      children: [
        for (final setting in settings)
          pw.TableRow(
            children: [
              cell(setting.label.replaceAll('₂', '2')),
              cell(setting.value.replaceAll('₂', '2')),
            ],
          ),
      ],
    );
  }

  pw.Widget _cylinderTable(
    domain.DivePlan plan,
    PlanOutcome outcome,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    final roles = const TankRoleResolver().rolesFor(plan);
    final usageByTank = {
      for (final usage in outcome.tankUsages) usage.tankId: usage,
    };

    pw.Widget cell(String text, {bool header = false}) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 7.2,
          fontWeight: header ? pw.FontWeight.bold : null,
        ),
      ),
    );

    return pw.Table(
      border: pw.TableBorder.all(width: 0.4),
      tableWidth: pw.TableWidth.min,
      children: [
        pw.TableRow(
          children: [
            cell(labels.cylinderName, header: true),
            cell(labels.cylinderRole, header: true),
            cell(labels.gas, header: true),
            cell(labels.cylinderSize, header: true),
            cell(labels.cylinderStart, header: true),
            cell(labels.cylinderUsed, header: true),
            cell(labels.cylinderEnd, header: true),
          ],
        ),
        for (final tank in plan.tanks)
          pw.TableRow(
            children: [
              cell(tank.name ?? labels.gasName(tank.gasMix)),
              cell(
                planSlateTankRoleName(
                  roles[tank.id] ?? tank.role,
                  labels,
                  isBailoutDiluentOn(plan, tank),
                ),
              ),
              cell(labels.gasName(tank.gasMix)),
              cell(units.formatTankVolume(tank.volume, tank.workingPressure)),
              cell(units.formatPressure(tank.startPressure)),
              cell(
                usageByTank[tank.id] == null
                    ? '--'
                    : units.formatVolume(usageByTank[tank.id]!.litersUsed),
              ),
              cell(
                usageByTank[tank.id] == null
                    ? '--'
                    : units.formatPressure(
                        usageByTank[tank.id]!.remainingPressure,
                      ),
              ),
            ],
          ),
      ],
    );
  }

  pw.Widget _profileChart(
    List<PlanSlateProfilePoint> profile,
    UnitFormatter units,
    List<PlanScheduleRow> schedule,
    PlanSlateLabels labels,
  ) {
    const width = 510.0;
    const height = 134.0;
    const left = 44.0;
    const right = 12.0;
    const top = 12.0;
    const bottom = 30.0;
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
    const chartWidth = width - left - right;
    const chartHeight = height - top - bottom;
    final depthUnitScale = units.convertDepth(1);
    final depthStep =
        _niceInterval(paddedMaxDepth * depthUnitScale) / depthUnitScale;
    final timeStep = _niceInterval(paddedMaxTime / 60) * 60;
    double x(double seconds) => left + chartWidth * seconds / paddedMaxTime;
    // Match PlanChartGeometry: the surface is at the top and depth increases
    // down the page.
    double plotY(double depth) => top + chartHeight * depth / paddedMaxDepth;
    // PdfGraphics has its origin at the bottom-left; the overlay widgets use
    // the top-left origin used by the UI chart.
    double canvasY(double depth) => height - plotY(depth);
    final meanDepth = _meanDepth(profile);
    const plotRight = width - right;
    const plotBottom = height - bottom;
    const textStyle = pw.TextStyle(fontSize: 7, color: PdfColors.grey700);

    // Keep adjacent short stops readable without covering the ascent line.
    final stopLabels = <(ScheduleLine, double, double)>[];
    for (final line in scheduleLines(schedule)) {
      if (line.row.kind != PlanScheduleRowKind.stop) continue;
      final xPos = (x(line.row.runtimeSeconds.toDouble()) + 2)
          .clamp(left, plotRight - 42)
          .toDouble();
      var yPos = plotY(line.row.depthMeters) + 2;
      for (final (_, priorX, priorY) in stopLabels) {
        if (xPos - priorX < 42 && (yPos - priorY).abs() < 10) {
          yPos = priorY + 10;
        }
      }
      stopLabels.add((line, xPos, yPos.clamp(top, plotBottom - 10).toDouble()));
    }
    return pw.SizedBox(
      width: width,
      height: height,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: const PdfPoint(width, height),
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
                ..setStrokeColor(PdfColor.fromHex('#1565C0'))
                ..setLineWidth(2.4)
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
            left: 0,
            top: top - 3,
            child: pw.Text(units.depthSymbol, style: textStyle),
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
          if (meanDepth > 0)
            pw.Positioned(
              right: 4,
              top: plotY(meanDepth) - 11,
              child: pw.Text(
                '${labels.mean} ${units.formatDepth(meanDepth)}',
                style: textStyle,
              ),
            ),
          for (final (line, xPos, yPos) in stopLabels)
            pw.Positioned(
              left: xPos,
              top: yPos,
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 2,
                  vertical: 1,
                ),
                color: PdfColors.white,
                child: pw.Text(
                  '${units.formatDepth(line.row.depthMeters, decimals: 0)} · '
                  '${line.durationLabel("'")}',
                  style: const pw.TextStyle(
                    fontSize: 6,
                    color: PdfColors.grey700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static double _niceInterval(double maxValue) {
    if (maxValue <= 0) return 5;
    if (maxValue <= 10) return 2;
    if (maxValue <= 20) return 5;
    if (maxValue <= 50) return 10;
    if (maxValue <= 100) return 20;
    return 30;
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

  pw.Widget _subTitle(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 3, bottom: 2),
    child: pw.Text(
      text,
      style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
    ),
  );

  pw.Widget _runtimeTable(
    PlanOutcome outcome,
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
      tableWidth: pw.TableWidth.min,
      children: [
        pw.TableRow(
          children: [
            cell(labels.depth, header: true),
            cell(labels.duration, header: true),
            cell(labels.runtime, header: true),
            cell(labels.gas, header: true),
          ],
        ),
        for (final line in scheduleLines(outcome.schedule))
          pw.TableRow(
            children: [
              for (final text in planSlateRuntimeCells(
                line,
                units,
                gasName: labels.gasName,
              ))
                cell(text),
            ],
          ),
      ],
    );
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
      tableWidth: pw.TableWidth.min,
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

  /// ASCII stand-ins for the on-screen arrows: the slate's built-in font has
  /// no arrow glyphs, and a missing glyph prints as a box.
  static String _pdfGlyph(PlanScheduleRowKind kind) => switch (kind) {
    PlanScheduleRowKind.descent => 'v',
    PlanScheduleRowKind.level => '=',
    PlanScheduleRowKind.ascent => '^',
    PlanScheduleRowKind.stop => '-',
  };

  pw.Widget _gasTable(
    domain.DivePlan plan,
    PlanOutcome outcome,
    UnitFormatter units,
    PlanSlateLabels labels,
  ) {
    final columns = planSlateGasTableColumns(outcome.tankUsages);

    String tankLabel(String tankId) {
      final tank = plan.tanks.where((t) => t.id == tankId).firstOrNull;
      if (tank == null) return '--';
      return tank.name ?? labels.gasName(tank.gasMix);
    }

    pw.Widget cell(String text, {bool header = false}) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 7.5,
          fontWeight: header ? pw.FontWeight.bold : null,
        ),
      ),
    );

    return pw.Table(
      border: pw.TableBorder.all(width: 0.4),
      tableWidth: pw.TableWidth.min,
      children: [
        pw.TableRow(
          children: [
            cell(labels.gas, header: true),
            cell(units.volumeSymbol, header: true),
            cell('%', header: true),
            if (columns.problemSolving)
              cell(
                '${labels.problemSolving} (${units.volumeSymbol})',
                header: true,
              ),
            if (columns.turn) cell(labels.turnAt, header: true),
            if (columns.minGas) cell(labels.minGas, header: true),
          ],
        ),
        for (final usage in outcome.tankUsages)
          pw.TableRow(
            children: [
              cell(tankLabel(usage.tankId)),
              cell(units.convertVolume(usage.litersUsed).toStringAsFixed(0)),
              cell('${usage.percentUsed.toStringAsFixed(0)}%'),
              if (columns.problemSolving)
                cell(
                  planSlateProblemSolvingCell(
                    usage.problemSolvingLiters,
                    units,
                  ),
                ),
              if (columns.turn)
                cell(
                  planSlateGasLimitCell(
                    usage.turnPressureBar,
                    usage.turnPressureGap,
                    units,
                    labels,
                  ),
                ),
              if (columns.minGas)
                cell(
                  planSlateGasLimitCell(
                    usage.minGasBar,
                    usage.minGasGap,
                    units,
                    labels,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  pw.Widget _rangeGrid(
    RangeTable table,
    UnitFormatter units,
    PlanSlateLabels labels, {
    required bool graphic,
  }) {
    pw.Widget cell(String text, {bool header = false, bool flag = false}) =>
        pw.Container(
          color: graphic && header ? PdfColor.fromHex('#1565C0') : null,
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: pw.Text(
            text,
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: header || flag ? pw.FontWeight.bold : null,
              color: flag
                  ? PdfColors.red900
                  : graphic && header
                  ? PdfColors.white
                  : null,
            ),
          ),
        );

    String depthLabel(double delta) => delta == 0
        ? labels.base
        : '${delta > 0 ? '+' : '-'}${units.formatDepth(delta.abs(), decimals: 0)}';
    String timeLabel(int delta) => delta == 0
        ? labels.base
        : '${delta > 0 ? '+' : '-'}${labels.minutes('${delta.abs()}')}';

    return pw.Table(
      border: pw.TableBorder.all(width: 0.4),
      tableWidth: pw.TableWidth.min,
      children: [
        pw.TableRow(
          children: [
            cell('', header: true),
            for (final timeDelta in table.timeDeltas)
              cell(timeLabel(timeDelta), header: true),
          ],
        ),
        for (var d = 0; d < table.depthDeltas.length; d++)
          pw.TableRow(
            children: [
              cell(depthLabel(table.depthDeltas[d]), header: true),
              for (final rangeCell in table.cells[d])
                if (rangeCell == null)
                  cell('--')
                else
                  cell(
                    '${planScheduleMinutes(rangeCell.outcome).tts}',
                    flag: !rangeCell.outcome.isDiveable,
                  ),
            ],
          ),
      ],
    );
  }
}
