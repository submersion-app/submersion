part of 'plan_slate_pdf_service.dart';

/// Only a zero delta can make different scenario keys aliases. Compare the
/// actual plan and unrounded solver outputs too, never the printed minutes.
/// Lost cylinders are separate events even if their gases are identical.
List<DeviationOutcome> slateDeviations(
  domain.DivePlan plan,
  PlanOutcome base,
  List<DeviationOutcome> deviations,
  double depth,
  int minutes,
) {
  bool matches(DeviationOutcome d, domain.DivePlan p, PlanOutcome other) {
    final o = d.outcome;
    const equal = DeepCollectionEquality();
    // Background plan snapshots omit display metadata. It cannot change a
    // scenario, unlike the cylinder selection, segment IDs or solver inputs.
    final scenario = d.plan.copyWith(
      name: p.name,
      createdAt: p.createdAt,
      updatedAt: p.updatedAt,
    );
    List<Object?> signature(PlanOutcome value) => [
      value.schedule,
      value.tankUsages,
      value.issues,
      value.stops,
      value.segmentOutcomes,
      value.runtimeSeconds,
      value.ttsAtBottom,
      value.ascentStartSeconds,
      value.cnsEnd,
      value.otuTotal,
      value.esotTotal,
      value.overhead,
      value.setpointChanges,
      value.authoredDecoSeconds,
    ];
    return scenario == p &&
        o.isDiveable == other.isDiveable &&
        equal.equals(signature(o), signature(other));
  }

  return deviations.where((d) {
    final noChange = switch (d.key) {
      'deeper' => depth == 0,
      'longer' => minutes == 0,
      _ => depth == 0 && minutes == 0,
    };
    if (noChange) {
      return !matches(d, plan, base);
    }
    if (d.key == 'both' && (depth == 0 || minutes == 0)) {
      return !deviations.any(
        (v) =>
            v.key == (depth == 0 ? 'longer' : 'deeper') &&
            matches(d, v.plan, v.outcome),
      );
    }
    return true;
  }).toList();
}

class _SlateLayout {
  final UnitFormatter units;
  final PlanSlateLabels l;
  final bool printable;
  const _SlateLayout(this.units, this.l, {required this.printable});

  pw.BoxDecoration rule({
    double width = .55,
    PdfColor color = PdfColors.black,
  }) => pw.BoxDecoration(
    border: pw.Border(
      bottom: pw.BorderSide(width: width, color: color),
    ),
  );

  static const blue = PdfColor.fromInt(0xff1565c0);
  static const orange = PdfColor.fromInt(0xffa95200);
  static const ink = PdfColor.fromInt(0xff192635);
  static const tint = PdfColor.fromInt(0xfff2f6fb);
  static const warm = PdfColor.fromInt(0xfffff2e5);

  pw.Widget text(
    String value, {
    double size = 8.5,
    bool bold = false,
    PdfColor color = ink,
    bool right = false,
  }) => pw.Text(
    value.replaceAll('₂', '2'),
    textAlign: right ? pw.TextAlign.right : null,
    style: pw.TextStyle(
      fontSize: size,
      color: printable ? PdfColors.black : color,
      fontWeight: bold ? pw.FontWeight.bold : null,
    ),
  );
  pw.Widget column(List<pw.Widget> children) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: children,
  );
  pw.Widget pair(pw.Widget left, pw.Widget right) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(child: left),
      pw.SizedBox(width: 9),
      pw.Expanded(child: right),
    ],
  );
  pw.Widget footer(pw.Context c) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 5),
    padding: const pw.EdgeInsets.only(top: 3),
    decoration: pw.BoxDecoration(
      border: pw.Border(
        top: pw.BorderSide(
          width: 0.5,
          color: printable ? PdfColors.black : PdfColors.blueGrey300,
        ),
      ),
    ),
    child: pw.Row(
      children: [
        if (printable) text('! ${l.warning}', size: 8),
        pw.Spacer(),
        text('${c.pageNumber} / ${c.pagesCount}', size: 8, bold: true),
      ],
    ),
  );

  pw.Widget header(
    domain.DivePlan plan,
    PlanOutcome o,
    int low,
    int high,
    double? meanDepth,
  ) {
    final data = planSlateHeader(
      plan,
      o,
      units,
      l,
      gfLow: low,
      gfHigh: high,
      meanDepth: meanDepth,
    );
    return pw.Container(
      decoration: printable
          ? rule(width: 1)
          : pw.BoxDecoration(
              color: blue,
              borderRadius: pw.BorderRadius.circular(7),
            ),
      padding: printable
          ? const pw.EdgeInsets.only(bottom: 5)
          : const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: pw.Row(
        children: [
          pw.Expanded(
            flex: 6,
            child: column([
              text(plan.name, size: 19, bold: true, color: PdfColors.white),
              pw.SizedBox(height: 2),
              text(data.subtitle, size: 9, color: PdfColors.white),
            ]),
          ),
          for (final (label, value) in data.metrics)
            pw.Expanded(
              child: pw.Column(
                children: [
                  text(
                    label.toUpperCase(),
                    size: 7.5,
                    bold: true,
                    color: PdfColors.white,
                  ),
                  pw.SizedBox(height: 3),
                  text(value, size: 10, bold: true, color: PdfColors.white),
                ],
              ),
            ),
        ],
      ),
    );
  }

  pw.Widget title(
    String name, {
    String suffix = '',
    String detail = '',
    bool emergency = false,
  }) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 4, bottom: 2.5),
    padding: pw.EdgeInsets.symmetric(
      horizontal: printable ? 0 : 5,
      vertical: printable ? 1.8 : 2.5,
    ),
    decoration: printable
        ? rule()
        : pw.BoxDecoration(
            color: emergency ? warm : tint,
            borderRadius: pw.BorderRadius.circular(4),
            border: pw.Border.all(
              width: .5,
              color: emergency ? PdfColors.orange200 : PdfColors.blue100,
            ),
          ),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: text(
            '${name.toUpperCase()}$suffix',
            bold: true,
            size: 9,
            color: emergency ? orange : blue,
          ),
        ),
        if (detail.isNotEmpty)
          text(detail, size: 8, color: emergency ? orange : ink),
      ],
    ),
  );

  pw.TableRow row(
    List<pw.Widget> cells,
    int index, {
    PdfColor accent = blue,
    double padding = .6,
    double inset = 3,
  }) => pw.TableRow(
    repeat: index < 0,
    decoration: printable
        ? rule(
            width: index < 0 ? 0.45 : 0.25,
            color: index < 0 ? PdfColors.grey700 : PdfColors.grey300,
          )
        : pw.BoxDecoration(
            color: index < 0
                ? accent
                : index.isEven
                ? tint
                : PdfColors.white,
          ),
    children: [
      for (final child in cells)
        pw.Padding(
          padding: pw.EdgeInsets.symmetric(
            horizontal: inset,
            vertical: padding,
          ),
          child: child,
        ),
    ],
  );
  pw.TableRow headings(
    List<String> names, {
    PdfColor accent = blue,
    double inset = 3,
  }) => row(
    [
      for (final name in names)
        text(name, bold: true, color: PdfColors.white, size: 8.2),
    ],
    -1,
    accent: accent,
    padding: 1.7,
    inset: inset,
  );
  pw.Table table(List<int> widths, List<pw.TableRow> rows) => pw.Table(
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths: {
      for (final (i, w) in widths.indexed) i: pw.FlexColumnWidth(w.toDouble()),
    },
    children: rows,
  );

  String reading(double? volume, double? pressure) =>
      '${units.formatVolume(volume)} / ${units.formatPressure(pressure)}';
  List<String> limits(PlanTankUsage u) {
    final notes = planSlateGasNotes(u);
    String limit(double? bar, PlanGasLimitGap? gap) =>
        planSlateGasLimitCell(bar, gap, units, l);
    return [
      if (u.reserveViolation) '! ${l.reserve}',
      if (notes.problemSolving)
        l.problemSolvingReading(
          '${planSlateProblemSolvingCell(u.problemSolvingLiters, units)} / ${units.formatPressure(u.problemSolvingPressure)}',
        ),
      if (u.turnPressureGap == PlanGasLimitGap.noStartPressure &&
          u.minGasGap == PlanGasLimitGap.noStartPressure)
        l.gasLimitsNoStartPressure
      else ...[
        if (notes.turn)
          '${l.turnAt}: ${limit(u.turnPressureBar, u.turnPressureGap)}',
        if (notes.minGas) '${l.minGas}: ${limit(u.minGasBar, u.minGasGap)}',
      ],
    ];
  }

  pw.Widget gauge(PlanTankUsage u, bool emergency) {
    final start = u.startPressure;
    // The domain caps usedPressure at the cylinder's start. Only the
    // drawn bar is bounded. A deficit must stay visible in the percentage.
    final end = u.remainingPressure;
    if (start == null || start <= 0 || end == null) return text('--');
    final used = start - end;
    if (printable) return text('${(100 * used / start).round()}%', bold: true);

    final fraction = (used / start).clamp(0.0, 1.0);
    return pw.LayoutBuilder(
      builder: (context, box) => pw.CustomPaint(
        size: PdfPoint(box!.maxWidth, 5),
        painter: (canvas, size) {
          canvas
            ..setFillColor(emergency ? PdfColors.orange100 : PdfColors.blue100)
            ..drawRRect(0, 0, size.x, 5, 2, 2)
            ..fillPath();
          final width = size.x * fraction;
          final radius = width < 4 ? width / 2 : 2.0;
          canvas
            ..setFillColor(emergency ? orange : blue)
            ..drawRRect(0, 0, width, 5, radius, radius)
            ..fillPath();
        },
      ),
    );
  }

  List<int> get pressureWidths => printable ? [16, 17, 15] : [17, 18, 13];

  pw.Widget cylinders(
    domain.DivePlan plan,
    PlanOutcome o,
    BailoutOutcome? bailout,
  ) {
    final roles = const TankRoleResolver().rolesFor(plan);
    final tanks = {
      for (final t in [...?bailout?.bailoutTanks, ...plan.tanks]) t.id: t,
    };
    final nominal = {for (final u in o.tankUsages) u.tankId: u};
    final emergency = {
      for (final u in bailout?.bailoutTankUsages ?? <PlanTankUsage>[])
        u.tankId: u,
    };
    final ids = {
      for (final t in plan.tanks) t.id,
      ...tanks.keys,
      ...nominal.keys,
      ...emergency.keys,
    };
    return table(
      [21, 9, 8, 17, 48],
      [
        row(
          [
            for (final name in [
              '${l.cylinders} / ${l.cylinderRole}',
              l.gas,
              l.cylinderSize,
              l.cylinderStart,
            ])
              text(name, bold: true, size: 8.2, color: PdfColors.white),
            table(pressureWidths, [
              headings([l.cylinderUsed, l.cylinderEnd, l.pressure]),
            ]),
          ],
          -1,
          padding: 0,
        ),
        for (final (i, id) in ids.indexed)
          row(
            [
              if (tanks[id] case final tank?) ...[
                text(
                  [
                    ?tank.name,
                    planSlateTankRoleName(
                      roles[id] ?? tank.role,
                      l,
                      isBailoutDiluentOn(plan, tank),
                    ),
                  ].join(' · '),
                  bold: true,
                ),
                text(l.gasName(tank.gasMix)),
                text(units.formatTankVolume(tank.volume, tank.workingPressure)),
              ] else ...[
                text(id),
                text('--'),
                text('--'),
              ],
              text(
                reading(
                  nominal[id]?.totalLiters ?? emergency[id]?.totalLiters,
                  tanks[id]?.startPressure ??
                      nominal[id]?.startPressure ??
                      emergency[id]?.startPressure,
                ),
              ),
              readings(
                nominal[id],
                emergency[id],
                roles[id] == TankRole.bailout,
              ),
            ],
            i,
            padding: printable ? 3 : 3.5,
          ),
      ],
    );
  }

  // A bailout reading already includes use before the fault. Keep both
  // complete scenarios for shared bottles, ignoring idle bailout placeholders.
  pw.Widget readings(
    PlanTankUsage? base,
    PlanTankUsage? bailout,
    bool dedicated,
  ) {
    final showBase =
        base != null &&
        (!dedicated || base.litersUsed != 0 || limits(base).isNotEmpty);
    final dual = showBase && bailout != null;
    final scenarios = [
      if (showBase) (base, false),
      if (bailout != null) (bailout, true),
    ];
    // Keep the three cells in the same nested row so a wrapped warning
    // or imperial value cannot displace one reading into the other scenario.
    return table(pressureWidths, [
      if (scenarios.isEmpty)
        pw.TableRow(children: [text('--'), text('--'), text('--')]),
      for (final (u, conditional) in scenarios)
        pw.TableRow(
          children: [
            for (final value in [
              reading(u.litersUsed, u.usedPressure),
              reading(u.remainingLiters, u.remainingPressure),
            ])
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 3),
                child: column([
                  if (dual)
                    text(
                      conditional
                          ? l.tankRoleName(TankRole.bailout, false)
                          : '${l.planLabel} A',
                      bold: true,
                      size: 8,
                      color: conditional ? orange : blue,
                    ),
                  text(value, color: conditional ? orange : ink),
                ]),
              ),
            column([
              gauge(u, conditional),
              for (final warning in limits(u))
                text(
                  warning,
                  size: 8,
                  bold: true,
                  color: u.reserveViolation ? PdfColors.red900 : ink,
                ),
            ]),
          ],
        ),
    ]);
  }

  // Draw in PDF coordinates. The offline fonts cannot supply arrow glyphs.
  pw.Widget mark(PlanScheduleRowKind kind, PdfColor color) => pw.CustomPaint(
    size: const PdfPoint(9, 9),
    painter: (c, size) {
      c
        ..setStrokeColor(printable ? PdfColors.black : color)
        ..setLineWidth(1.3);
      switch (kind) {
        case PlanScheduleRowKind.stop:
          c
            ..setLineWidth(2)
            ..moveTo(2.5, 1)
            ..lineTo(2.5, 8)
            ..moveTo(6.5, 1)
            ..lineTo(6.5, 8);
        case PlanScheduleRowKind.level:
          c
            ..moveTo(.5, 4.5)
            ..lineTo(8, 4.5)
            ..moveTo(5, 7.5)
            ..lineTo(8, 4.5)
            ..lineTo(5, 1.5);
        case PlanScheduleRowKind.descent:
        case PlanScheduleRowKind.ascent:
          final up = kind == PlanScheduleRowKind.ascent;
          final tip = up ? 8.0 : 1.0;
          final wing = up ? 5.0 : 4.0;
          c
            ..moveTo(4.5, 9 - tip)
            ..lineTo(4.5, tip)
            ..moveTo(1.5, wing)
            ..lineTo(4.5, tip)
            ..lineTo(7.5, wing);
      }
      c.strokePath();
    },
  );

  pw.Widget schedule(
    List<ScheduleLine> lines, {
    bool emergency = false,
    Map<int, double> switches = const {},
    int offset = 0,
  }) {
    final accent = emergency ? orange : blue;
    return table(
      [34, 39, 17, 39, 25, 23],
      [
        headings(
          [l.depth, l.duration, l.runtime, l.gas, l.ppO2, l.end],
          accent: accent,
          inset: 1.25,
        ),
        for (final (i, line) in lines.indexed)
          scheduleRow(line, i, accent, switches[offset + i]),
      ],
    );
  }

  pw.TableRow scheduleRow(
    ScheduleLine line,
    int i,
    PdfColor accent,
    double? target,
  ) {
    final cells = planSlateRuntimeCells(line, units, gasName: l.gasName);
    return row(
      [
        pw.Row(
          children: [
            mark(line.row.kind, accent),
            pw.SizedBox(width: 3),
            pw.Expanded(child: text(cells.first)),
          ],
        ),
        for (final value in cells.getRange(1, 4)) text(value),
        // As in the runtime table, the deeper-end reading on an ascent
        // can differ from the target reached during that same row.
        column([
          text(cells[4], bold: target != null),
          if (target != null && !ppO2ShowsSetpoint(line.row.ppO2, target))
            text(
              l.setpointFlag?.call(target) ?? 'SP ${target.toStringAsFixed(2)}',
              bold: true,
            ),
        ]),
        text(cells[5]),
      ],
      i,
      inset: 1.25,
    );
  }

  String totals(PlanOutcome o) {
    final m = planScheduleMinutes(o);
    return 'RT ${m.runtime} · ${l.tts(l.minutes('${m.tts}'))}';
  }

  // Each ascent has its own tissue trace. No entry means no label.
  pw.Widget zone(double depth) =>
      text(l.decoZoneFrom(units.formatDepth(depth, decimals: 0)), bold: true);

  String bailoutPoint(BailoutOutcome b) {
    if (b.gasGap != null) return '';
    final start = bailoutScheduleMinutes(b).ascentStart;
    final depth = units.formatDepth(b.worstCase.depthMeters, decimals: 0);
    return " @ $start' · $depth";
  }

  List<pw.Widget> summary(BailoutOutcome b) {
    if (b.gasGap != null) {
      return [
        text(
          planSlateBailoutLine(b, units, l),
          bold: true,
          color: PdfColors.red900,
        ),
      ];
    }
    return [
      if (b.decoZoneEntryMeters case final z?) ...[
        zone(z),
        pw.SizedBox(height: 3),
      ],
      if (!b.sufficient)
        text(l.bailoutInsufficient, bold: true, color: PdfColors.red900),
    ];
  }

  // Round the complete schedule before paginating. Break only between
  // lines and repeat the scenario and column headings on continuation.
  static const chunk = 16;
  Iterable<pw.Widget> schedules(PlanOutcome o, BailoutOutcome? b) sync* {
    final base = scheduleLines(o.schedule);
    final switches = setpointChangesByRow(o.schedule, o.setpointChanges);
    // The solver can return hypothetical rows even when no gas reaches depth.
    final escape = scheduleLines(
      b?.gasGap == null ? b?.worstCaseRows ?? [] : [],
    );
    for (
      var i = 0;
      i == 0 || i < base.length || i < escape.length;
      i += chunk
    ) {
      final left = column([
        if (i == 0 || i < base.length) ...[
          title(l.runtimeTable, detail: totals(o)),
          if (o.decoZoneEntryMeters case final z?) ...[
            zone(z),
            pw.SizedBox(height: 3),
          ],
          schedule(
            base.skip(i).take(chunk).toList(),
            switches: switches,
            offset: i,
          ),
        ],
      ]);
      if (b == null) {
        yield left;
      } else {
        yield pair(
          left,
          column([
            if (i == 0 || i < escape.length) ...[
              title(
                i == 0
                    ? l.tankRoleName(TankRole.bailout, false)
                    : l.bailoutSchedule,
                suffix: i == 0 ? bailoutPoint(b) : '',
                emergency: true,
                detail: b.gasGap != null
                    ? ''
                    : i == 0
                    ? planSlateBailoutLine(b, units, l)
                    : l.bailoutTts('${bailoutScheduleMinutes(b).tts}'),
              ),
              if (i == 0) ...summary(b),
              if (i < escape.length)
                schedule(escape.skip(i).take(chunk).toList(), emergency: true),
              // Per-cylinder use includes gas consumed before the failure.
              if (b.gasGap == null && i + chunk >= escape.length) ...[
                pw.SizedBox(height: 3),
                text(
                  '${l.requiredGas} ${units.formatVolume(b.worstCase.litersRequired)} · '
                  '${l.usableGas} ${units.formatVolume(b.usableLiters)}',
                  bold: true,
                ),
              ],
            ],
          ]),
        );
      }
    }
  }

  // Explain exactly the issues that make the engine mark this variant
  // undiveable, once per distinct user-facing message.
  Set<String> reasons(PlanOutcome outcome) => {
    for (final issue in outcome.issues)
      if (issue.severity == PlanIssueSeverity.critical)
        l.issueText?.call(issue, units) ?? issue.message,
  };

  String depthDelta(double d) => d == 0
      ? l.base
      : '${d > 0 ? "+" : "-"}${units.formatDepth(d.abs(), decimals: 0)}';
  String timeDelta(int t) =>
      t == 0 ? l.base : '${t > 0 ? "+" : "-"}${l.minutes("${t.abs()}")}';

  // Only omit the time labels when every computed cell at this depth
  // shares the issue. A missing variant is never a warning.
  Iterable<String> rangeWarnings(RangeTable range) sync* {
    for (final (i, row) in range.cells.indexed) {
      final times = <String, List<int>>{};
      for (final cell in row.nonNulls) {
        for (final reason in reasons(cell.outcome)) {
          (times[reason] ??= []).add(cell.timeDelta);
        }
      }
      for (final entry in times.entries) {
        final when = entry.value.length == row.nonNulls.length
            ? ''
            : ' (${entry.value.map(timeDelta).join(", ")})';
        yield '! ${depthDelta(range.depthDeltas[i])}$when · ${entry.key}';
      }
    }
  }

  pw.Widget grid(RangeTable r, List<String> notes) => column([
    title(l.rangeTableTts),
    table(
      [for (var i = 0; i <= r.timeDeltas.length; i++) 1],
      [
        headings([l.depth, ...r.timeDeltas.map(timeDelta)]),
        for (final (i, d) in r.depthDeltas.indexed)
          row([
            text(depthDelta(d)),
            for (final cell in r.cells[i])
              if (cell == null)
                text('--')
              else
                text(
                  '${!cell.outcome.isDiveable ? "! " : ""}${planScheduleMinutes(cell.outcome).tts}',
                  bold: !cell.outcome.isDiveable,
                  color: cell.outcome.isDiveable ? ink : PdfColors.red900,
                ),
          ], i),
      ],
    ),
    for (final note in notes.take(3)) text(note, color: PdfColors.red900),
  ]);
  pw.Widget configuration(List<PlanSlateSetting> values) => column([
    title(l.plannerSettings),
    table(
      [63, 37],
      [
        for (final (i, s) in values.indexed)
          row(
            [
              text(s.label, bold: !printable, size: 8),
              text(s.value, bold: printable, right: true, size: 8),
            ],
            i,
            padding: printable ? 0.3 : 0.4,
          ),
      ],
    ),
  ]);

  Iterable<pw.Widget> alternatives({
    required int columns,
    required List<pw.Widget> beforeSettings,
    required List<DeviationOutcome> deviations,
    required List<LostGasOutcome> lostGas,
    required String Function(DeviationOutcome) name,
    required RangeTable? range,
    required List<PlanSlateSetting> settings,
  }) sync* {
    final cases = [
      for (final d in deviations) (name(d), d.outcome),
      for (final lost in lostGas)
        (
          l.lostGasLabel(
            [?lost.tank.name, l.gasName(lost.tank.gasMix)].join(' · '),
          ),
          lost.outcome,
        ),
    ];
    final hasGrid = range != null && !range.isEmpty;
    final notes = hasGrid ? rangeWarnings(range).toList() : <String>[];
    final extra = <String>[
      for (final note in notes.skip(3)) '${l.rangeTableTts} · $note',
    ];
    // With three short variants, give each one its own column and
    // choose the configuration layout independently below them.
    final across =
        cases.length == 3 &&
        settings.length <= 42 &&
        cases.every((c) => c.$2.schedule.length <= chunk);
    final blocks = <pw.Widget>[];
    for (final (label, o) in cases) {
      final warnings = reasons(o);
      final entry = o.decoZoneEntryMeters;
      for (final reason in warnings.skip(3)) {
        extra.add('! $label · $reason');
      }
      final lines = scheduleLines(o.schedule);
      final switches = setpointChangesByRow(o.schedule, o.setpointChanges);
      for (var i = 0; i == 0 || i < lines.length; i += chunk) {
        blocks.add(
          column([
            if (!across) title(l.contingencies, detail: totals(o)),
            pw.Row(
              children: [
                pw.Expanded(
                  child: text(
                    '${o.isDiveable ? "" : "! "}$label',
                    color: o.isDiveable ? blue : PdfColors.red900,
                    bold: true,
                    size: across ? 8.5 : 9,
                  ),
                ),
                if (across)
                  text(totals(o), size: 8)
                else if (entry != null)
                  pw.Flexible(child: zone(entry)),
              ],
            ),
            if (across && entry != null) zone(entry),
            pw.SizedBox(height: 3),
            schedule(
              lines.skip(i).take(chunk).toList(),
              switches: switches,
              offset: i,
            ),
            if (i + chunk >= lines.length && warnings.isNotEmpty) ...[
              pw.SizedBox(height: 2),
              for (final reason in warnings.take(3))
                text('! $reason', color: PdfColors.red900),
            ],
          ]),
        );
      }
    }
    pw.Widget three(List<pw.Widget> columns) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final (index, child) in columns.indexed) ...[
          if (index != 0) pw.SizedBox(width: 7),
          pw.Expanded(child: child),
        ],
      ],
    );
    // Finish the schedules in reading order. An unpaired final schedule
    // can share the last row with the range grid or configuration.
    final pending = <pw.Widget>[];
    if (across) {
      yield column([title(l.contingencies), three(blocks)]);
    } else {
      for (final group in blocks.slices(2)) {
        if (group.length == 2) {
          yield pair(group.first, group.last);
        } else {
          pending.add(group.first);
        }
      }
    }
    if (hasGrid) pending.add(grid(range, notes));
    if (extra.isNotEmpty || beforeSettings.isNotEmpty || settings.isEmpty) {
      if (pending.isNotEmpty) {
        yield pair(pending.first, pending.elementAtOrNull(1) ?? pw.SizedBox());
      }
      pending.clear();
      for (final note in extra) {
        yield text(note, color: PdfColors.red900);
      }
      yield* beforeSettings;
    }
    if (settings.isEmpty) return;

    // Keep the configuration last and rightmost, including on continuation
    // pages. A long configuration is broken into bounded pairs of tables.
    if (columns == 1) {
      yield pair(column(pending), configuration(settings));
      return;
    }
    if (pending.length == 2) yield pair(pending.first, pending.last);
    final side = pending.length == 1 ? pending.single : null;
    if (columns == 2 && side != null) {
      final split = (settings.length + 1) ~/ 2;
      yield three([
        side,
        configuration(settings.take(split).toList()),
        configuration(settings.skip(split).toList()),
      ]);
      return;
    }
    if (columns == 3 && settings.length <= 42) {
      // Leave room for the grid above the first settings column.
      final headRows = side == null
          ? 0
          : notes.length + (range?.depthDeltas.length ?? 0) + 5;
      final count = ((settings.length + headRows) / 3).ceil();
      final first = (settings.length - 2 * count).clamp(0, settings.length);
      final split = first + (settings.length - first) ~/ 2;
      yield three([
        column([
          ?side,
          if (first > 0) configuration(settings.take(first).toList()),
        ]),
        configuration(settings.sublist(first, split)),
        configuration(settings.sublist(split)),
      ]);
      return;
    }
    for (final (i, rows) in settings.slices(48).indexed) {
      final n = rows.length ~/ 2;
      yield pair(
        column([
          if (i == 0) ?side,
          if (n > 0) configuration(rows.take(n).toList()),
        ]),
        configuration(rows.skip(n).toList()),
      );
    }
  }
}
