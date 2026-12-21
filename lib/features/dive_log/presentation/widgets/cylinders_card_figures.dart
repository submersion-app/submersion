import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_lookup.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_cursor_line.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_figure.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Cylinders card's per-cylinder figures for [dive]: the stored dive's
/// when locked; in a sitting, the cylinders as the diver is editing them,
/// as their pressures and figure already are, so an unchanged cylinder reads
/// what it reads locked and an edited one reads its edit (issue #5308).
List<CylinderSac> watchCylinderSacs(
  WidgetRef ref,
  Dive dive, {
  required bool inSitting,
  required Map<String, List<TankPressurePoint>>? tankPressures,
}) {
  if (!inSitting) {
    return ref.watch(cylinderSacProvider(dive.id)).value ??
        const <CylinderSac>[];
  }
  final switches = ref.watch(gasSwitchesProvider(dive.id)).value;
  return ref
      .watch(gasAnalysisServiceProvider)
      .calculateCylinderSac(
        dive: dive,
        profile: dive.profile,
        gasSwitches: switches == null || switches.isEmpty ? null : switches,
        tankPressures: tankPressures == null || tankPressures.isEmpty
            ? null
            : tankPressures,
      );
}

/// A cylinder's consumption items on the Cylinders card, one per lane the
/// diver [display]s. RMV needs this cylinder's own volume; without one the
/// RMV item is omitted here (the summary row carries the volume hint, not
/// every cylinder). Only called when [CylinderSac.hasValidSac] is true.
/// [sharedRmv] is the diver's RMV over the time this cylinder shared with
/// another (issue #5810).
List<String> cylinderConsumptionItems(
  AppLocalizations l10n,
  UnitFormatter units,
  GasConsumptionDisplay display,
  CylinderSac cylinder, {
  required double? sharedRmv,
}) {
  final rmv = cylinder.rmv;
  return [
    if (display.showsSac)
      '${l10n.gasConsumption_sac} ${units.formatSac(cylinder.sacRate!)}',
    if (display.showsRmv && rmv != null)
      cylinderRmvItem(l10n, units, rmv, sharedTotal: sharedRmv),
  ];
}

/// A cylinder's RMV item on the Cylinders card: its own [rmv], or, for one
/// breathed in turns with another over one shared time (a sidemount pair),
/// its share against the diver's RMV over that time, [sharedTotal] (see
/// `sharedWindowRmv`, issue #5810): "RMV 8.1 of 14.8 L/min".
String cylinderRmvItem(
  AppLocalizations l10n,
  UnitFormatter units,
  double rmv, {
  required double? sharedTotal,
}) => sharedTotal == null
    ? '${l10n.gasConsumption_rmv} ${units.formatRmv(rmv)}'
    : l10n.diveLog_cylinders_rmvShare(
        formatFixedForDisplay(units.convertRmv(rmv), units.rmvDecimals),
        units.formatRmv(sharedTotal),
      );

/// A CCR cylinder's loop use as the Cylinders card shows it: litres per
/// minute when its size is known, else the pressure it lost per minute
/// (issue #1908), never both. Null off the loop.
String? loopUseRate(UnitFormatter units, CylinderSac? cylinder) {
  if (cylinder?.loopRate case final liters?) return units.formatRmv(liters);
  if (cylinder?.loopBarRate case final bar?) {
    return units.formatLoopPressureRate(bar);
  }
  return null;
}

/// The note under a cylinder whose transmitter stopped part way (issue
/// #5308): its readings say nothing about the rest of the dive, so the
/// figures read the start and end pressures, and the card says why they
/// disagree with the series. Null for any other cylinder.
Widget? partialSeriesNote(
  BuildContext context, {
  required String tankId,
  required CylinderSac? cylinderSac,
}) {
  final coverage = cylinderSac?.seriesCoverage;
  final usage = cylinderSac?.usageDuration;
  if (cylinderSac == null ||
      !cylinderSac.partialSeries ||
      coverage == null ||
      usage == null) {
    return null;
  }
  final theme = Theme.of(context);
  final minutes = usage.inSeconds / 60;
  return Text(
    context.l10n.diveLog_cylinders_partialSeries(
      '${(coverage * minutes).round()}',
      '${minutes.round()}',
    ),
    key: Key('tank-partial-series-$tankId'),
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
}

/// What a cylinder's figure on the Cylinders card says, but for the
/// cursor's own reading, which only the figure follows: its size and rated
/// pressure (the preset filling a tank's gaps), its start, end and used
/// labels, the widest its cursor label gets, and, for an Avelo Hydrotank,
/// the widest its water label gets. Read once per cylinder, so the card can
/// give every figure the widest one's width (issue #5805).
typedef CylinderFigureLabels = ({
  double? volumeLiters,
  double? ratedPressure,
  String start,
  String end,
  String? used,
  String? nowReserve,
  String? waterReserve,
});

/// [tank]'s figure labels on [dive], read from its pressure [series] and
/// the chart's [cursorLine] for it.
CylinderFigureLabels cylinderFigureLabels(
  AppLocalizations l10n,
  UnitFormatter units,
  Dive dive,
  DiveTank tank, {
  required List<TankPressurePoint>? series,
  required TankCursorLine? cursorLine,
}) {
  final (start, end) = resolvedTankPressures(tank, series);
  final used = start != null && end != null ? start - end : null;
  // An Avelo Hydrotank's drop is water pumped in, not gas used (#4657); a
  // surface supply hose has no gas used either (#5753), but no water.
  final unmeasured = tank.role.isUnmeasuredBreathingGas;
  final waterDriven = tank.role == TankRole.hydrotank;
  final preset = tank.presetName != null
      ? TankPresets.byName(tank.presetName!)
      : null;
  // The figure is full at the tank's rated pressure, so a short fill shows
  // as a tank never quite full; the preset fills in a tank's own gaps. A
  // zero or negative value is "not recorded", not a rating, so it is a gap.
  double? positive(double? value) => value != null && value > 0 ? value : null;
  final volume = positive(tank.volume) ?? preset?.volumeLiters;
  // A Hydrotank that shows a water label somewhere on the dive keeps the
  // label's line where it has none (before the computer's first gas
  // remaining), so the card keeps its height while the cursor moves. On a
  // phone nothing beside the figure is taller than it (issue #5041).
  final keepsWaterLine =
      waterDriven &&
      volume != null &&
      start != null &&
      // A pressure to read the water at: the end, or the chart's line under
      // the cursor.
      (end != null || cursorLine != null) &&
      dive.profile.any((p) => p.aveloGasRemaining != null);
  return (
    volumeLiters: volume,
    ratedPressure: positive(tank.workingPressure) ?? preset?.workingPressureBar,
    start: l10n.diveLog_cylinders_figureStart(units.formatPressure(start)),
    end: l10n.diveLog_cylinders_figureEnd(units.formatPressure(end)),
    used: !unmeasured && used != null && used >= 0
        ? l10n.diveLog_cylinders_figureUsed(units.formatPressure(used))
        : null,
    nowReserve: cursorPressureLabel(l10n, units, cursorLine, cursorLine?.peak),
    waterReserve: keepsWaterLine
        ? hydrotankWaterLabel(l10n, units, volume)
        : null,
  );
}

/// The label at the profile cursor's [pressure] on [line], marked when the
/// line is an estimate. Null without a pressure.
String? cursorPressureLabel(
  AppLocalizations l10n,
  UnitFormatter units,
  TankCursorLine? line,
  double? pressure,
) {
  if (line == null || pressure == null) return null;
  final shown = units.formatPressure(pressure);
  return line.estimated
      ? l10n.diveLog_cylinders_figureNowEstimated(shown)
      : l10n.diveLog_cylinders_figureNow(shown);
}

/// The water label under an Avelo Hydrotank's figure: [liters] of water.
String hydrotankWaterLabel(
  AppLocalizations l10n,
  UnitFormatter units,
  double liters,
) => l10n.diveLog_cylinders_figureWater(
  units.formatVolume(
    liters,
    decimals: units.settings.volumeUnit == VolumeUnit.liters ? 1 : 2,
  ),
);

/// The style of an Avelo Hydrotank's water label and of its reserve:
/// tabular digits, so the label at the cursor, never more water than the
/// tank holds, is no wider than its reserve, and the row keeps the card's
/// shared figure width while the cursor moves (issue #5805).
TextStyle? hydrotankWaterStyle(ThemeData theme) => theme.textTheme.bodySmall
    ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// The widest figure among [figures], measured in [context] as the card
/// draws them (issue #5805): the figure with its labels on one line, or a
/// Hydrotank's water label under it when that is wider. Every row's figure
/// column takes this width, so the details start at one x on every row.
double sharedFigureWidth(
  BuildContext context,
  Iterable<CylinderFigureLabels> figures,
) {
  final waterStyle = DefaultTextStyle.of(
    context,
  ).style.merge(hydrotankWaterStyle(Theme.of(context)));
  return figures.fold(0.0, (widest, f) {
    final figure = TankFigure.widthFor(
      context,
      volumeLiters: f.volumeLiters,
      startLabel: f.start,
      endLabel: f.end,
      usedLabel: f.used,
      nowLabelReserve: f.nowReserve,
    );
    final water = f.waterReserve == null
        ? 0.0
        : _textWidth(context, f.waterReserve!, waterStyle);
    return math.max(widest, math.max(figure, water));
  });
}

/// [text]'s width on one line in [style], as a Text in [context] draws it.
double _textWidth(BuildContext context, String text, TextStyle style) {
  final defaults = DefaultTextStyle.of(context);
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    textHeightBehavior: defaults.textHeightBehavior,
    textWidthBasis: defaults.textWidthBasis,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}
