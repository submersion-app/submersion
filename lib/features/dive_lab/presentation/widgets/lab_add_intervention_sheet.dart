import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_intervention.dart';
import 'package:submersion/features/dive_lab/presentation/info/lab_info.dart';
import 'package:submersion/features/dive_lab/presentation/lab_format.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_draft_provider.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_request_inputs_provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Opens the "add an intervention" sheet for the lab draft of [diveId].
Future<void> showLabAddInterventionSheet(
  BuildContext context, {
  required String diveId,
  required LabRequestInputs inputs,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => LabAddInterventionSheet(diveId: diveId, inputs: inputs),
  );
}

/// Kinds the lab offers, in display order.
const List<InterventionKind> kLabInterventionKinds = [
  InterventionKind.switchGas,
  InterventionKind.loseTank,
  InterventionKind.shiftAscent,
  InterventionKind.ascendNow,
  InterventionKind.changeGf,
  InterventionKind.shareGas,
  InterventionKind.bailOut,
  InterventionKind.ascentPolicy,
];

/// The marker value for "every bailout cylinder" in the bailout picker.
const String _kAllBailout = '__all_bailout__';

bool _isLosable(DiveTank t) =>
    t.role == TankRole.deco ||
    t.role == TankRole.stage ||
    t.role == TankRole.bailout ||
    t.role == TankRole.pony ||
    t.isTravelGas;

/// The marker value for "a hypothetical cylinder" in the switch-gas picker.
const String _kHypothetical = '__hypothetical__';

class LabAddInterventionSheet extends ConsumerStatefulWidget {
  const LabAddInterventionSheet({
    super.key,
    required this.diveId,
    required this.inputs,
  });

  final String diveId;
  final LabRequestInputs inputs;

  @override
  ConsumerState<LabAddInterventionSheet> createState() =>
      _LabAddInterventionSheetState();
}

class _LabAddInterventionSheetState
    extends ConsumerState<LabAddInterventionSheet> {
  InterventionKind? _selected;

  // switchGas
  String? _switchTankId;
  final _o2 = TextEditingController(text: '50');
  final _he = TextEditingController(text: '0');
  late final TextEditingController _volume;
  late final TextEditingController _pressure;

  // loseTank
  String? _loseTankId;

  // shiftAscent
  int _shiftMinutes = 5;
  bool _earlier = true;

  // changeGf
  late int _gfLow;
  late int _gfHigh;

  // shareGas
  double _buddyFactor = 2.0;

  // bailOut
  String _bailoutTankId = _kAllBailout;

  // ascentPolicy
  int _ascentRateMPerMin = 9;

  /// The stepper's starting value, the settings rate rounded to its whole
  /// metres; an untouched stepper records no rate, whatever the setting's
  /// fraction.
  late final int _initialAscentRateMPerMin;
  bool _lastStopSix = false;
  int _extraLastStopMinutes = 0;
  int _gasSwitchStopSeconds = 0;

  @override
  void initState() {
    super.initState();
    final units = ref.read(unitFormatterProvider);
    _volume = TextEditingController(
      text: formatDecimalForInput(units.convertVolume(11.1)),
    );
    _pressure = TextEditingController(
      text: formatDecimalForInput(units.convertPressure(200)),
    );
    _gfLow = widget.inputs.settings.gfLowPercent;
    _gfHigh = widget.inputs.settings.gfHighPercent;
    _buddyFactor = widget.inputs.settings.buddyFactor;
    _ascentRateMPerMin = widget.inputs.settings.ascentRate.round().clamp(3, 18);
    _initialAscentRateMPerMin = _ascentRateMPerMin;
    _lastStopSix = widget.inputs.settings.lastStopDepth >= 5.0;
    _gasSwitchStopSeconds = widget.inputs.settings.gasSwitchStopSeconds;
    final tanks = widget.inputs.tanks;
    _switchTankId = tanks.isEmpty ? _kHypothetical : tanks.first.id;
    final losable = tanks.where(_isLosable).toList();
    _loseTankId = losable.isEmpty ? null : losable.first.id;
  }

  @override
  void dispose() {
    _o2.dispose();
    _he.dispose();
    _volume.dispose();
    _pressure.dispose();
    super.dispose();
  }

  List<InterventionKind> _available() {
    final draft = ref.read(labDraftProvider(widget.diveId));
    final present = draft.interventions.map((i) => i.kind).toSet();
    final isOc = widget.inputs.diveMode == DiveMode.oc;
    final losable = widget.inputs.tanks.any(_isLosable);
    return [
      for (final k in kLabInterventionKinds)
        if (!present.contains(k) &&
            (k != InterventionKind.switchGas || isOc) &&
            (k != InterventionKind.bailOut || !isOc) &&
            (k != InterventionKind.loseTank || losable))
          k,
    ];
  }

  /// The hypothetical cylinder the fields describe, or null while any of
  /// them holds text that cannot be read (the field shows why). A blank field
  /// keeps its default: 21% O2, no helium, 11.1 L, 200 bar.
  HypotheticalTankRef? _hypotheticalTank(UnitFormatter units) {
    double? read(TextEditingController c, double blank) =>
        switch (readNumber(c.text, allowNegative: false)) {
          NumberValue(:final value) => value,
          NumberBlank() => blank,
          NumberInvalid() => null,
        };
    final o2 = read(_o2, 21);
    final he = read(_he, 0);
    final volume = read(_volume, units.convertVolume(11.1));
    final pressure = read(_pressure, units.convertPressure(200));
    if (o2 == null || he == null || volume == null || pressure == null) {
      return null;
    }
    if (o2 < 1 ||
        o2 > 100 ||
        he > 99 ||
        o2 + he > 100 ||
        volume <= 0 ||
        pressure <= 0 ||
        ![o2, he, volume, pressure].every((v) => v.isFinite)) {
      return null;
    }
    return HypotheticalTankRef(
      gasMix: GasMix(o2: o2, he: he),
      volumeLiters: units.volumeToLiters(volume),
      startPressureBar: units.pressureToBar(pressure),
    );
  }

  ScenarioIntervention? _build(UnitFormatter units) {
    switch (_selected) {
      case InterventionKind.switchGas:
        if (_switchTankId == _kHypothetical) {
          final tank = _hypotheticalTank(units);
          return tank == null ? null : SwitchGasIntervention(tank: tank);
        }
        final id = _switchTankId;
        return id == null
            ? null
            : SwitchGasIntervention(tank: ExistingTankRef(id));
      case InterventionKind.loseTank:
        final id = _loseTankId;
        return id == null ? null : LoseTankIntervention(tankId: id);
      case InterventionKind.shiftAscent:
        return ShiftAscentIntervention(
          deltaSeconds: (_earlier ? -1 : 1) * _shiftMinutes * 60,
        );
      case InterventionKind.ascendNow:
        return const AscendNowIntervention();
      case InterventionKind.changeGf:
        return ChangeGfIntervention(
          gfLow: _gfLow,
          gfHigh: _gfHigh < _gfLow ? _gfLow : _gfHigh,
        );
      case InterventionKind.shareGas:
        return ShareGasIntervention(buddyFactor: _buddyFactor);
      case InterventionKind.bailOut:
        if (_bailoutTankId == _kAllBailout) return const BailOutIntervention();
        if (_bailoutTankId == _kHypothetical) {
          final tank = _hypotheticalTank(units);
          return tank == null ? null : BailOutIntervention(tank: tank);
        }
        return BailOutIntervention(tank: ExistingTankRef(_bailoutTankId));
      case InterventionKind.ascentPolicy:
        final s = widget.inputs.settings;
        final lastStop = _lastStopSix ? 6.0 : 3.0;
        return AscentPolicyIntervention(
          ascentRate: _ascentRateMPerMin == _initialAscentRateMPerMin
              ? null
              : _ascentRateMPerMin.toDouble(),
          lastStopDepth: lastStop == s.lastStopDepth ? null : lastStop,
          extraLastStopSeconds: _extraLastStopMinutes == 0
              ? null
              : _extraLastStopMinutes * 60,
          gasSwitchStopSeconds: _gasSwitchStopSeconds == s.gasSwitchStopSeconds
              ? null
              : _gasSwitchStopSeconds,
        );
      case null:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final available = _available();
    final selected = _selected;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InfoTitleRow(
              title: Text(
                l10n.diveLab_sheet_title,
                style: theme.textTheme.titleMedium,
              ),
              label: l10n.diveLab_sheet_title,
              info: (context) =>
                  labInterventionsInfo(context.l10n, infoUnits(context)),
            ),
            const SizedBox(height: 8),
            if (available.isEmpty)
              Text(l10n.diveLab_sheet_allAdded)
            else
              for (final kind in available)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_iconFor(kind)),
                  title: Text(labKindName(l10n, kind)),
                  subtitle: Text(labKindDescription(l10n, kind)),
                  selected: kind == selected,
                  onTap: () => setState(() => _selected = kind),
                ),
            if (selected != null) ...[
              const Divider(),
              _editorFor(selected, units, l10n, theme),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  final i = _build(units);
                  if (i == null) return;
                  ref
                      .read(labDraftProvider(widget.diveId).notifier)
                      .addIntervention(i);
                  Navigator.of(context).pop();
                },
                child: Text(l10n.diveLab_sheet_add),
              ),
            ],
          ],
        ),
      ),
    );
  }

  IconData _iconFor(InterventionKind kind) => switch (kind) {
    InterventionKind.switchGas => Icons.swap_horiz,
    InterventionKind.loseTank => Icons.remove_circle_outline,
    InterventionKind.shiftAscent => Icons.schedule,
    InterventionKind.ascendNow => Icons.arrow_upward,
    InterventionKind.changeGf => Icons.tune,
    InterventionKind.shareGas => Icons.people_outline,
    InterventionKind.bailOut => Icons.emergency_share,
    InterventionKind.ascentPolicy => Icons.rule,
  };

  Widget _editorFor(
    InterventionKind kind,
    UnitFormatter units,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    switch (kind) {
      case InterventionKind.switchGas:
        return _switchGasEditor(units, l10n);
      case InterventionKind.loseTank:
        return _loseTankEditor(l10n);
      case InterventionKind.shiftAscent:
        return _shiftAscentEditor(l10n, theme);
      case InterventionKind.ascendNow:
        return const SizedBox.shrink();
      case InterventionKind.changeGf:
        return _gfEditor(l10n);
      case InterventionKind.shareGas:
        return _shareGasEditor(l10n, theme);
      case InterventionKind.bailOut:
        return _bailOutEditor(units, l10n);
      case InterventionKind.ascentPolicy:
        return _ascentPolicyEditor(units, l10n, theme);
    }
  }

  String? _numberError(TextEditingController c) {
    final parseError = invalidNumberText(context, c.text, allowNegative: false);
    if (parseError != null) return parseError;
    if (c == _o2 || c == _he) {
      final o2 = switch (readNumber(_o2.text, allowNegative: false)) {
        NumberValue(:final value) => value,
        _ => 21.0,
      };
      final he = switch (readNumber(_he.text, allowNegative: false)) {
        NumberValue(:final value) => value,
        _ => 0.0,
      };
      if ((c == _o2 && (o2 < 1 || o2 > 100)) ||
          (c == _he && (he > 99 || o2 + he > 100))) {
        return context.l10n.passport_logFill_invalidMix;
      }
    } else if (readNumber(c.text) case NumberValue(:final value)) {
      if (value <= 0) return context.l10n.transmitters_validation_positive;
    }
    return null;
  }

  Widget _hypotheticalFields(UnitFormatter units, AppLocalizations l10n) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _o2,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.diveLab_sheet_o2,
                    errorText: _numberError(_o2),
                    errorMaxLines: 4,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _he,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.diveLab_sheet_he,
                    errorText: _numberError(_he),
                    errorMaxLines: 4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _volume,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.diveLab_sheet_volume(units.volumeSymbol),
                    errorText: _numberError(_volume),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _pressure,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.diveLab_sheet_startPressure(
                      units.pressureSymbol,
                    ),
                    errorText: _numberError(_pressure),
                  ),
                ),
              ),
            ],
          ),
        ],
      );

  Widget _bailOutEditor(UnitFormatter units, AppLocalizations l10n) {
    final tanks = widget.inputs.tanks;
    final bailout = tanks.where((t) => t.role == TankRole.bailout).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _bailoutTankId,
          decoration: InputDecoration(
            labelText: l10n.diveLab_sheet_bailoutTank,
          ),
          items: [
            DropdownMenuItem(
              value: _kAllBailout,
              child: Text(l10n.diveLab_sheet_allBailout),
            ),
            for (final t in bailout.inGasOrder)
              DropdownMenuItem(
                value: t.id,
                child: Text(labTankName(l10n, tanks, t.id)),
              ),
            DropdownMenuItem(
              value: _kHypothetical,
              child: Text(l10n.diveLab_sheet_hypothetical),
            ),
          ],
          onChanged: (v) => setState(() => _bailoutTankId = v ?? _kAllBailout),
        ),
        if (_bailoutTankId == _kHypothetical) _hypotheticalFields(units, l10n),
      ],
    );
  }

  Widget _stepperRow(
    ThemeData theme,
    String label,
    String value, {
    required VoidCallback? onMinus,
    required VoidCallback? onPlus,
  }) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(icon: const Icon(Icons.remove), onPressed: onMinus),
        Text(value, style: theme.textTheme.titleMedium),
        IconButton(icon: const Icon(Icons.add), onPressed: onPlus),
      ],
    );
  }

  Widget _ascentPolicyEditor(
    UnitFormatter units,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final rateShown = units.convertDepth(_ascentRateMPerMin.toDouble());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepperRow(
          theme,
          l10n.diveLab_sheet_ascentRate(units.depthSymbol),
          rateShown.toStringAsFixed(
            rateShown == rateShown.roundToDouble() ? 0 : 1,
          ),
          onMinus: _ascentRateMPerMin > 3
              ? () => setState(() => _ascentRateMPerMin--)
              : null,
          onPlus: _ascentRateMPerMin < 18
              ? () => setState(() => _ascentRateMPerMin++)
              : null,
        ),
        Row(
          children: [
            Expanded(child: Text(l10n.diveLab_sheet_lastStop)),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(units.formatDepth(3, decimals: 0)),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(units.formatDepth(6, decimals: 0)),
                ),
              ],
              selected: {_lastStopSix},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _lastStopSix = s.first),
            ),
          ],
        ),
        _stepperRow(
          theme,
          l10n.diveLab_sheet_extraLastStop,
          '$_extraLastStopMinutes',
          onMinus: _extraLastStopMinutes > 0
              ? () => setState(() => _extraLastStopMinutes--)
              : null,
          onPlus: _extraLastStopMinutes < 10
              ? () => setState(() => _extraLastStopMinutes++)
              : null,
        ),
        _stepperRow(
          theme,
          l10n.diveLab_sheet_gasSwitchStop,
          '$_gasSwitchStopSeconds',
          onMinus: _gasSwitchStopSeconds > 0
              ? () => setState(() => _gasSwitchStopSeconds -= 30)
              : null,
          onPlus: _gasSwitchStopSeconds < 180
              ? () => setState(() => _gasSwitchStopSeconds += 30)
              : null,
        ),
      ],
    );
  }

  Widget _switchGasEditor(UnitFormatter units, AppLocalizations l10n) {
    final tanks = widget.inputs.tanks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _switchTankId,
          decoration: InputDecoration(labelText: l10n.diveLab_sheet_cylinder),
          items: [
            for (final t in tanks.inGasOrder)
              DropdownMenuItem(
                value: t.id,
                child: Text(labTankName(l10n, tanks, t.id)),
              ),
            DropdownMenuItem(
              value: _kHypothetical,
              child: Text(l10n.diveLab_sheet_hypothetical),
            ),
          ],
          onChanged: (v) => setState(() => _switchTankId = v),
        ),
        if (_switchTankId == _kHypothetical) _hypotheticalFields(units, l10n),
      ],
    );
  }

  Widget _loseTankEditor(AppLocalizations l10n) {
    final tanks = widget.inputs.tanks;
    final losable = tanks.where(_isLosable).toList();
    if (losable.isEmpty) return Text(l10n.diveLab_sheet_noCandidates);
    return DropdownButtonFormField<String>(
      initialValue: _loseTankId,
      decoration: InputDecoration(labelText: l10n.diveLab_sheet_cylinder),
      items: [
        for (final t in losable.inGasOrder)
          DropdownMenuItem(
            value: t.id,
            child: Text(labTankName(l10n, tanks, t.id)),
          ),
      ],
      onChanged: (v) => setState(() => _loseTankId = v),
    );
  }

  Widget _shiftAscentEditor(AppLocalizations l10n, ThemeData theme) {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.remove),
          onPressed: _shiftMinutes > 1
              ? () => setState(() => _shiftMinutes--)
              : null,
        ),
        Text(
          '$_shiftMinutes ${l10n.diveLab_sheet_minutes}',
          style: theme.textTheme.titleMedium,
        ),
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: () => setState(() => _shiftMinutes++),
        ),
        const SizedBox(width: 12),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text(l10n.diveLab_sheet_earlier)),
            ButtonSegment(value: false, label: Text(l10n.diveLab_sheet_later)),
          ],
          selected: {_earlier},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _earlier = s.first),
        ),
      ],
    );
  }

  Widget _gfEditor(AppLocalizations l10n) {
    Widget slider(String label, int value, ValueChanged<int> onChanged) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$label: $value%'),
              Slider(
                value: value.toDouble(),
                min: 10,
                max: 100,
                divisions: 18,
                onChanged: AppHaptics.of(context).slider(
                  (v) => onChanged(v.round()),
                  min: 10,
                  max: 100,
                  stepped: true,
                ),
              ),
            ],
          ),
        );
    return Row(
      children: [
        slider(
          l10n.divePlanner_label_gfLow,
          _gfLow,
          (v) => setState(() => _gfLow = v),
        ),
        const SizedBox(width: 16),
        slider(
          l10n.divePlanner_label_gfHigh,
          _gfHigh,
          (v) => setState(() => _gfHigh = v),
        ),
      ],
    );
  }

  Widget _shareGasEditor(AppLocalizations l10n, ThemeData theme) {
    return Row(
      children: [
        Text(l10n.diveLab_sheet_buddyFactor),
        const SizedBox(width: 12),
        IconButton(
          icon: const Icon(Icons.remove),
          onPressed: _buddyFactor > 1.0
              ? () => setState(() => _buddyFactor -= 0.5)
              : null,
        ),
        Text(
          'x${_buddyFactor.toStringAsFixed(1)}',
          style: theme.textTheme.titleMedium,
        ),
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: _buddyFactor < 3.0
              ? () => setState(() => _buddyFactor += 0.5)
              : null,
        ),
      ],
    );
  }
}
