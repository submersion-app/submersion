import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where a re-read dive's fresh values come from.
enum HandSetReviewSource { computer, file }

/// Asks the diver, before a re-parse or resync, which of the values they set
/// by hand to keep (issue #4909): the dive's, and a re-parse's cylinder
/// values too (issue #5057). [changes] are the values the fresh parse would
/// replace, as `previewReparse` and `previewHandSetChanges` list them.
///
/// Every value starts on Keep. Returns the changes the diver chose to
/// replace, empty when they keep them all, or null when they cancel.
Future<List<HandSetReviewChange>?> showHandSetReviewDialog(
  BuildContext context, {
  required List<HandSetReviewChange> changes,
  required HandSetReviewSource source,
  required UnitFormatter units,
}) => showDialog<List<HandSetReviewChange>>(
  context: context,
  builder: (context) =>
      HandSetReviewDialog(changes: changes, source: source, units: units),
);

/// The dialog [showHandSetReviewDialog] shows.
class HandSetReviewDialog extends StatefulWidget {
  const HandSetReviewDialog({
    super.key,
    required this.changes,
    required this.source,
    required this.units,
  });

  final List<HandSetReviewChange> changes;
  final HandSetReviewSource source;
  final UnitFormatter units;

  @override
  State<HandSetReviewDialog> createState() => _HandSetReviewDialogState();
}

class _HandSetReviewDialogState extends State<HandSetReviewDialog> {
  /// By identity: each change is one row.
  Set<HandSetReviewChange> _replace = Set.identity();

  /// The dive's own values, then each cylinder's by its number. The sort is
  /// stable, so the values of one cylinder keep their order.
  late final List<HandSetReviewChange> _rows = widget.changes.sortedBy<num>(
    (change) => change is CylinderHandSetChange ? change.cylinderNumber : 0,
  );

  void _choose(HandSetReviewChange change, {required bool replace}) =>
      setState(() {
        _replace = Set.identity()
          ..addAll(
            replace
                ? [..._replace, change]
                : [
                    for (final c in _replace)
                      if (!identical(c, change)) c,
                  ],
          );
      });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final fromComputer = widget.source == HandSetReviewSource.computer;
    return AlertDialog(
      title: Text(
        fromComputer
            ? l10n.handSetReview_reparseTitle
            : l10n.handSetReview_resyncTitle,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.handSetReview_message),
            for (final change in _rows) ...[
              const SizedBox(height: 16),
              Text(
                handSetReviewLabel(change, l10n),
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              ...switch (handSetReviewValueTexts(change, widget.units, l10n)) {
                (:final stored, :final parsed) => [
                  Text(l10n.handSetReview_yours(stored)),
                  Text(
                    (fromComputer
                        ? l10n.handSetReview_fromComputer
                        : l10n.handSetReview_fromFile)(parsed),
                  ),
                ],
              },
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                key: ValueKey('handSetChoice_${handSetReviewKey(change)}'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(l10n.handSetReview_keep),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(l10n.handSetReview_replace),
                  ),
                ],
                selected: {_replace.contains(change)},
                onSelectionChanged: (choice) =>
                    _choose(change, replace: choice.single),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop([
            for (final change in widget.changes)
              if (_replace.contains(change)) change,
          ]),
          child: Text(
            fromComputer
                ? l10n.common_action_reparse
                : l10n.handSetReview_resyncAction,
          ),
        ),
      ],
    );
  }
}

/// A key naming [change]'s row, unique within one review: the dive field's
/// name, or the cylinder's row id and field. Not the cylinder's number: a
/// legacy import can store two cylinders at one order, which then share it.
String handSetReviewKey(HandSetReviewChange change) => switch (change) {
  final HandSetChange c => c.field.name,
  final CylinderHandSetChange c => 'cylinder_${c.tankId}_${c.field.name}',
  _ => '${identityHashCode(change)}',
};

/// The name the review gives [change]'s value.
String handSetReviewLabel(HandSetReviewChange change, AppLocalizations l10n) =>
    switch (change) {
      final CylinderHandSetChange c => switch (c.field) {
        CylinderHandSetField.gasMix => l10n.handSetReview_cylinderGasMix(
          c.cylinderNumber,
        ),
        CylinderHandSetField.startPressure =>
          l10n.handSetReview_cylinderStartPressure(c.cylinderNumber),
        CylinderHandSetField.endPressure =>
          l10n.handSetReview_cylinderEndPressure(c.cylinderNumber),
        CylinderHandSetField.volume => l10n.handSetReview_cylinderVolume(
          c.cylinderNumber,
        ),
        CylinderHandSetField.role => l10n.handSetReview_cylinderRole(
          c.cylinderNumber,
        ),
      },
      final HandSetChange c => handSetFieldLabel(c.field, l10n),
      _ => '',
    };

/// [change]'s two values as the dialog shows them, either kind.
({String stored, String parsed}) handSetReviewValueTexts(
  HandSetReviewChange change,
  UnitFormatter units,
  AppLocalizations l10n,
) => switch (change) {
  final HandSetChange c => handSetValueTexts(c, units, l10n),
  final CylinderHandSetChange c => _cylinderValueTexts(c, units, l10n),
  _ => (stored: '', parsed: ''),
};

/// The most decimals a review adds to tell two values apart.
const _maxExtraDecimals = 3;

/// [stored] and [parsed] as [text] reads them, with one more decimal at a
/// time (`extra`, 0 for none) while they read the same, up to
/// [_maxExtraDecimals], so a row never offers a choice between what look
/// like equal values.
({String stored, String parsed}) _readApart(
  Object? stored,
  Object? parsed,
  String Function(Object? value, int extra) text,
) {
  var pair = (stored: text(stored, 0), parsed: text(parsed, 0));
  for (
    var extra = 1;
    extra <= _maxExtraDecimals && pair.stored == pair.parsed;
    extra++
  ) {
    pair = (stored: text(stored, extra), parsed: text(parsed, extra));
  }
  return pair;
}

/// A cylinder change's two values. When they would read the same, a
/// pressure or volume gains decimals and a mix shows its percentages.
({String stored, String parsed}) _cylinderValueTexts(
  CylinderHandSetChange change,
  UnitFormatter units,
  AppLocalizations l10n,
) => _readApart(
  change.storedValue,
  change.parsedValue,
  (value, extra) => cylinderHandSetValueText(
    change.field,
    value,
    units,
    l10n,
    workingPressureBar: change.workingPressureBar,
    precise: extra > 0,
    extraDecimals: extra > 0 ? extra : 1,
  ),
);

/// [value], in [CylinderHandSetField.valueIn]'s shape, as the diver reads
/// it, in their units. [precise] shows a mix's percentages and
/// [extraDecimals] more decimals than a value is normally shown at.
String cylinderHandSetValueText(
  CylinderHandSetField field,
  Object? value,
  UnitFormatter units,
  AppLocalizations l10n, {
  double? workingPressureBar,
  bool precise = false,
  int extraDecimals = 1,
}) {
  final extra = precise ? extraDecimals : 0;
  final text = switch ((field, value)) {
    (CylinderHandSetField.gasMix, (final double o2, final double he)) =>
      _mixText(l10n, o2, he, precise ? extra : null),
    (
      CylinderHandSetField.startPressure || CylinderHandSetField.endPressure,
      final double bar,
    ) =>
      units.formatPressure(bar, decimals: extra),
    (CylinderHandSetField.volume, final double liters) => _volumeText(
      liters,
      workingPressureBar,
      units,
      extra: extra,
      precise: precise,
    ),
    // A role this version does not know (a newer peer's) reads as stored.
    (CylinderHandSetField.role, final String name) =>
      TankRole.values
              .where((role) => role.name == name)
              .firstOrNull
              ?.localizedName(l10n) ??
          name,
    _ => null,
  };
  return text ?? l10n.common_placeholder_notSet;
}

/// A cylinder volume as the review reads it. Precise, it shows more
/// decimals than the volume normally is, so 11.12 L and 11.14 L, both
/// 11.1 L, read apart; in cubic feet it adds the litres, since two volumes
/// a preset matches both read as its rated capacity at any precision.
String _volumeText(
  double liters,
  double? workingPressureBar,
  UnitFormatter units, {
  required int extra,
  required bool precise,
}) {
  final literDecimals = UnitFormatter.tankVolumeLiterDecimals(liters) + extra;
  final text = units.formatTankVolume(
    liters,
    workingPressureBar,
    cuftDecimals: extra,
    literDecimals: precise ? literDecimals : null,
  );
  if (!precise || units.settings.volumeUnit != VolumeUnit.cubicFeet) {
    return text;
  }
  final litres = formatFixedForDisplay(liters, literDecimals);
  return '$text ($litres ${VolumeUnit.liters.symbol})';
}

/// The name the dive page gives [field].
String handSetFieldLabel(
  HandSetField field,
  AppLocalizations l10n,
) => switch (field) {
  HandSetField.maxDepth => DiveField.maxDepth.labelFor(l10n),
  HandSetField.avgDepth => DiveField.avgDepth.labelFor(l10n),
  HandSetField.runtime => DiveField.runtime.labelFor(l10n),
  HandSetField.entryTime => l10n.settings_conflict_field_entryTime,
  HandSetField.exitTime => l10n.settings_conflict_field_exitTime,
  HandSetField.bottomTime => DiveField.bottomTime.labelFor(l10n),
  HandSetField.waterTemp => DiveField.waterTemp.labelFor(l10n),
  HandSetField.diveMode => DiveField.diveMode.labelFor(l10n),
  HandSetField.gradientFactorLow => DiveField.gradientFactorLow.labelFor(l10n),
  HandSetField.gradientFactorHigh => DiveField.gradientFactorHigh.labelFor(
    l10n,
  ),
  HandSetField.decoAlgorithm => DiveField.decoAlgorithm.labelFor(l10n),
  HandSetField.decoConservatism => DiveField.decoConservatism.labelFor(l10n),
  HandSetField.diluent => DiveField.diluentGas.labelFor(l10n),
};

/// [change]'s two values as the dialog shows them. When they would read the
/// same, a depth or temperature gains decimals, a diluent its percentages
/// and a time its seconds.
({String stored, String parsed}) handSetValueTexts(
  HandSetChange change,
  UnitFormatter units,
  AppLocalizations l10n,
) => _readApart(
  change.storedValue,
  change.parsedValue,
  (value, extra) => handSetValueText(
    change.field,
    value,
    units,
    l10n,
    precise: extra > 0,
    extraDecimals: extra > 0 ? extra : 1,
  ),
);

/// [value], in [HandSetField.valueIn]'s shape, as the diver reads it, in
/// their units; [precise] gives a depth or temperature [extraDecimals] more
/// decimals, a diluent its percentages and a time its seconds.
String handSetValueText(
  HandSetField field,
  Object? value,
  UnitFormatter units,
  AppLocalizations l10n, {
  bool precise = false,
  int extraDecimals = 1,
}) {
  final decimals = 1 + (precise ? extraDecimals : 0);
  DateTime instant(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  final text = switch ((field, value)) {
    (HandSetField.maxDepth || HandSetField.avgDepth, final double depth) =>
      units.formatDepth(depth, decimals: decimals),
    (HandSetField.waterTemp, final double temp) => units.formatTemperature(
      temp,
      decimals: decimals,
    ),
    (HandSetField.runtime || HandSetField.bottomTime, final int seconds) =>
      _minutesSeconds(seconds),
    // The start: the entry time, or the dive's date when it has none.
    (HandSetField.entryTime, (final int? entry, final int date)) =>
      precise
          ? '${units.formatDate(instant(entry ?? date))} '
                '${l10n.formatter_connector_at} '
                '${units.formatTimeWithSeconds(instant(entry ?? date))}'
          : units.formatDateTime(instant(entry ?? date), l10n: l10n),
    (HandSetField.exitTime, final int ms) =>
      precise
          ? units.formatTimeWithSeconds(instant(ms))
          : units.formatTime(instant(ms)),
    (HandSetField.diveMode, final String code) => switch (DiveMode.fromCode(
      code,
    )) {
      DiveMode.oc => l10n.enum_diveMode_oc,
      DiveMode.ccr => l10n.enum_diveMode_ccr,
      DiveMode.scr => l10n.enum_diveMode_scr,
      DiveMode.gauge => l10n.enum_diveMode_gauge,
      DiveMode.freedive => l10n.enum_diveMode_freedive,
      DiveMode.snorkeling => l10n.enum_diveMode_snorkeling,
      DiveMode.unspecified => l10n.enum_diveMode_unspecified,
    },
    (
      HandSetField.gradientFactorLow || HandSetField.gradientFactorHigh,
      final int gf,
    ) =>
      '$gf%',
    (HandSetField.diluent, (final double o2, final double he)) => _mixText(
      l10n,
      o2,
      he,
      precise ? extraDecimals : null,
    ),
    (_, null) || (HandSetField.diluent, _) => null,
    (_, final Object other) => '$other',
  };
  return text ?? l10n.common_placeholder_notSet;
}

/// A mix by its name, "EAN32", and with [decimals] its percentages too,
/// "EAN32 (32.1/0.0)" in the diver's locale: two mixes a name rounds alike
/// must read apart.
String _mixText(AppLocalizations l10n, double o2, double he, int? decimals) {
  final name = GasMix(o2: o2, he: he).localizedName(l10n);
  return decimals == null
      ? name
      : '$name (${formatFixedForDisplay(o2, decimals)}/'
            '${formatFixedForDisplay(he, decimals)})';
}

/// [seconds] as minutes and seconds, "40:30": a value the diver typed to
/// the second must not read the same as the parse's.
String _minutesSeconds(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
