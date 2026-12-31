import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/features/unit_converter/domain/gas_rates.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_field_pair.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/cylinder_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/info_sheet/dive_terms.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Decimals each rate field is written with: cuft/min and bar/min sit near 1,
/// so they keep two.
const Map<GasRateField, int> _decimals = {
  GasRateField.rmvLiters: 1,
  GasRateField.rmvCuft: 2,
  GasRateField.sacBar: 2,
  GasRateField.sacPsi: 1,
};

/// RMV (volume per minute) and SAC (pressure per minute) in both systems,
/// joined through the cylinder the rate was measured on (see [litersPerBar]).
///
/// The rate typed last is held exactly and stays put when the cylinder
/// changes; the other three are derived from it.
class GasRateConverter extends ConsumerStatefulWidget {
  const GasRateConverter({super.key});

  @override
  ConsumerState<GasRateConverter> createState() => _GasRateConverterState();
}

class _GasRateConverterState extends ConsumerState<GasRateConverter> {
  final _rates = {
    for (final f in GasRateField.values) f: TextEditingController(),
  };
  final _customWater = TextEditingController();
  final _customBar = TextEditingController();
  final _customPsi = TextEditingController();
  var _errors = const <TextEditingController, String>{};

  /// Whether the diver has typed or picked anything. Until then the default
  /// cylinder follows the unit settings, which may load after this opens.
  bool _touched = false;

  GasRateField _last = GasRateField.rmvLiters;
  double? _lastValue;

  late TankPreset _preset;
  bool _custom = false;
  double? _waterLiters;
  double? _workingBar;

  @override
  void initState() {
    super.initState();
    _preset = defaultCylinder(ref.read(settingsProvider).volumeUnit);
  }

  @override
  void dispose() {
    for (final c in [..._rates.values, _customWater, _customBar, _customPsi]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Litres per bar of the chosen cylinder, or null while a custom one is
  /// incomplete.
  double? get _litersPerBar {
    if (!_custom) {
      return litersPerBar(_preset.volumeLiters, _preset.workingPressureBar);
    }
    // An unreadable or half-typed custom field ("." or "-") is not the value
    // in use, so it bridges nothing until it reads as a number; the figure it
    // replaced must not keep converting.
    if ([
      _customWater,
      _customBar,
      _customPsi,
    ].any((c) => _errors.containsKey(c) || isPendingNumber(c.text))) {
      return null;
    }
    final water = _waterLiters;
    final bar = _workingBar;
    if (water == null || bar == null || water <= 0 || bar <= 0) return null;
    return litersPerBar(water, bar);
  }

  /// Rewrites every rate field but the one typed last.
  void _recompute() {
    final value = _lastValue;
    final lpb = _litersPerBar;
    // The volume pair converts without a cylinder; only crossing to the
    // pressure pair needs one.
    final rates = value == null
        ? null
        : gasRatesFrom(_last, value, litersPerBar: lpb ?? double.nan);
    for (final MapEntry(key: field, value: controller) in _rates.entries) {
      if (field == _last) continue;
      final v = rates?.valueOf(field);
      controller.text = v == null || !v.isFinite
          ? ''
          : formatRoundedForInput(v, _decimals[field]!);
    }
    // A rewritten rate shows the value in use, so its error is gone.
    final typed = _rates[_last];
    setState(
      () => _errors = {
        for (final e in _errors.entries)
          if (e.key == typed || !_rates.containsValue(e.key)) e.key: e.value,
      },
    );
  }

  /// The value of [text] typed in [controller]: null when blank, nothing at
  /// all (and an error shown) when it cannot be read.
  ({double? value})? _read(
    TextEditingController controller,
    String text, {
    bool positive = false,
  }) {
    _touched = true;
    final others = {
      for (final e in _errors.entries)
        if (e.key != controller) e.key: e.value,
    };
    if (isPendingNumber(text)) {
      setState(() => _errors = others);
      return null;
    }
    final error = converterInputError(
      context,
      text,
      allowNegative: false,
      positive: positive,
    );
    if (error != null) {
      setState(() => _errors = {...others, controller: error});
      return null;
    }
    _errors = others;
    final read = readNumber(text, allowNegative: false);
    return (value: read is NumberValue ? read.value : null);
  }

  void _onRate(GasRateField field, String text) {
    final read = _read(_rates[field]!, text);
    if (read == null) return;
    _last = field;
    _lastValue = read.value;
    _recompute();
  }

  void _onPreset(TankPreset preset) {
    _touched = true;
    _preset = preset;
    _custom = false;
    _clearCustomErrors();
    _recompute();
  }

  void _onCustom() {
    // A chip calls back on every tap, the selected one included: a second tap
    // on Custom must keep what the diver typed there.
    if (_custom) return;
    _touched = true;
    // A custom cylinder starts from the one chosen, so it is never blank.
    _custom = true;
    _clearCustomErrors();
    _waterLiters = _preset.volumeLiters;
    _workingBar = _preset.workingPressureBar;
    _customWater.text = formatRoundedForInput(_preset.volumeLiters, 1);
    _writeWorkingPressure(except: null);
    _recompute();
  }

  /// Drops the custom cylinder fields' errors on a change of cylinder. A rate
  /// field's error stays: [_recompute] drops it only if it rewrites that
  /// field, and the one typed last keeps its unreadable text until fixed.
  void _clearCustomErrors() => _errors = {
    for (final e in _errors.entries)
      if (_rates.containsValue(e.key)) e.key: e.value,
  };

  void _writeWorkingPressure({required TextEditingController? except}) {
    final bar = _workingBar;
    if (except != _customBar) {
      _customBar.text = bar == null ? '' : formatRoundedForInput(bar, 1);
    }
    if (except != _customPsi) {
      _customPsi.text = bar == null
          ? ''
          : formatRoundedForInput(
              PressureUnit.bar.convert(bar, PressureUnit.psi),
              0,
            );
    }
    // A rewritten pressure field shows the pressure in use, so its error is
    // gone; left behind, it would also stop the cylinder bridging the rates.
    _errors = {
      for (final e in _errors.entries)
        if (e.key == except || (e.key != _customBar && e.key != _customPsi))
          e.key: e.value,
    };
  }

  // Each custom field recomputes whatever it read: an unreadable entry
  // bridges nothing (see [_litersPerBar]), so the pressure rates must clear
  // at once rather than keep figures from the cylinder before it.

  void _onCustomWater(String text) {
    final read = _read(_customWater, text, positive: true);
    if (read != null) _waterLiters = read.value;
    _recompute();
  }

  void _onCustomBar(String text) {
    final read = _read(_customBar, text, positive: true);
    if (read != null) {
      _workingBar = read.value;
      _writeWorkingPressure(except: _customBar);
    }
    _recompute();
  }

  void _onCustomPsi(String text) {
    final read = _read(_customPsi, text, positive: true);
    if (read != null) {
      final psi = read.value;
      _workingBar = psi == null
          ? null
          : PressureUnit.psi.convert(psi, PressureUnit.bar);
      _writeWorkingPressure(except: _customPsi);
    }
    _recompute();
  }

  /// Offers every quick-pick cylinder and Custom in a sheet, so the screen
  /// shows the one in use in a single row rather than ten chips. Closing the
  /// sheet without a pick changes nothing.
  Future<void> _openCylinderSheet(List<TankPreset> choices) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        // Large text can make the chips taller than the default sheet; it
        // grows and scrolls instead of clipping Custom off the bottom.
        isScrollControlled: true,
        // Grown to full height, it must still keep clear of the status bar.
        useSafeArea: true,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s16,
                Spacing.s24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Spacing.s16,
                children: [
                  Text(
                    sheet.l10n.unitConverter_rates_measuredOn,
                    style: Theme.of(sheet).textTheme.titleMedium,
                  ),
                  CylinderPicker(
                    selected: _custom ? null : _preset,
                    choices: choices,
                    customSelected: _custom,
                    onPreset: (preset) {
                      Navigator.of(sheet).pop();
                      // The converter can close under the sheet (another
                      // category, a resized window); then there is no one to
                      // tell.
                      if (mounted) _onPreset(preset);
                    },
                    onCustom: () {
                      Navigator.of(sheet).pop();
                      if (mounted) _onCustom();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.watch(unitFormatterProvider).settings;
    ref.listen(unitFormatterProvider.select((f) => f.settings.volumeUnit), (
      previous,
      next,
    ) {
      if (!_touched && previous != next) {
        _preset = defaultCylinder(next);
        _recompute();
      }
    });
    final theme = Theme.of(context);
    final litresYours = settings.volumeUnit == VolumeUnit.liters;
    final barYours = settings.pressureUnit == PressureUnit.bar;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s8),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    Widget rate(GasRateField field, String unit, String unitName, bool yours) =>
        ConverterNumberField(
          controller: _rates[field]!,
          unitLabel: unit,
          semanticLabel: l10n.unitConverter_fieldSemantics(switch (field) {
            GasRateField.rmvLiters ||
            GasRateField.rmvCuft => l10n.unitConverter_rates_rmvHeading,
            GasRateField.sacBar ||
            GasRateField.sacPsi => l10n.unitConverter_rates_sacHeading,
          }, unitName),
          isYourUnit: yours,
          errorText: _errors[_rates[field]],
          onChanged: (text) => _onRate(field, text),
        );

    Widget pair(Widget a, Widget b) => ConverterFieldPair(first: a, second: b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoTitleRow(
          title: heading(l10n.unitConverter_rates_rmvHeading),
          label: l10n.unitConverter_category_sacRmv,
          info: (context) => InfoContent(
            title: context.l10n.unitConverter_category_sacRmv,
            summary: context.l10n.info_unitConverter_rates_summary,
            terms: diveTermEntries(context.l10n, infoUnits(context), const [
              DiveTerm.rmv,
              DiveTerm.sac,
            ]),
          ),
        ),
        pair(
          rate(
            GasRateField.rmvLiters,
            UnitFormatter.perMinute(VolumeUnit.liters.symbol),
            l10n.unitConverter_unit_litersPerMinute,
            litresYours,
          ),
          rate(
            GasRateField.rmvCuft,
            UnitFormatter.perMinute(VolumeUnit.cubicFeet.symbol),
            l10n.unitConverter_unit_cuftPerMinute,
            !litresYours,
          ),
        ),
        const SizedBox(height: Spacing.s24),
        _CylinderRow(
          name: _custom
              ? l10n.unitConverter_cylinder_custom
              : _preset.displayName,
          onChange: () =>
              _openCylinderSheet(cylinderChoices(settings.volumeUnit)),
        ),
        if (_custom) ...[
          const SizedBox(height: Spacing.s16),
          ConverterNumberField(
            controller: _customWater,
            size: ConverterFieldSize.compact,
            unitLabel: VolumeUnit.liters.symbol,
            semanticLabel: l10n.unitConverter_fieldSemantics(
              l10n.unitConverter_cylinder_waterVolume,
              l10n.settings_units_volume_liters,
            ),
            isYourUnit: litresYours,
            errorText: _errors[_customWater],
            onChanged: _onCustomWater,
          ),
          const SizedBox(height: Spacing.s12),
          pair(
            ConverterNumberField(
              controller: _customBar,
              size: ConverterFieldSize.compact,
              unitLabel: PressureUnit.bar.symbol,
              semanticLabel: l10n.unitConverter_fieldSemantics(
                l10n.unitConverter_cylinder_workingPressure,
                l10n.settings_units_pressure_bar,
              ),
              isYourUnit: barYours,
              errorText: _errors[_customBar],
              onChanged: _onCustomBar,
            ),
            ConverterNumberField(
              controller: _customPsi,
              size: ConverterFieldSize.compact,
              unitLabel: PressureUnit.psi.symbol,
              semanticLabel: l10n.unitConverter_fieldSemantics(
                l10n.unitConverter_cylinder_workingPressure,
                l10n.settings_units_pressure_psi,
              ),
              isYourUnit: !barYours,
              errorText: _errors[_customPsi],
              onChanged: _onCustomPsi,
            ),
          ),
        ],
        const SizedBox(height: Spacing.s24),
        heading(l10n.unitConverter_rates_sacHeading),
        pair(
          rate(
            GasRateField.sacBar,
            UnitFormatter.perMinute(PressureUnit.bar.symbol),
            l10n.unitConverter_unit_barPerMinute,
            barYours,
          ),
          rate(
            GasRateField.sacPsi,
            UnitFormatter.perMinute(PressureUnit.psi.symbol),
            l10n.unitConverter_unit_psiPerMinute,
            !barYours,
          ),
        ),
        const SizedBox(height: Spacing.s16),
        // This converts a rate the diver knows; finding it out takes a dive.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(Icons.calculate),
            label: Text(l10n.gasCalculators_rmv_openFromDive),
            // Over the converter, so Back returns to the typed rates.
            onPressed: () =>
                context.pushOrReturnTo('$kGasCalculatorsRoutePrefix/rmv'),
          ),
        ),
      ],
    );
  }
}

/// The cylinder the rates are joined through, named in one row, with the
/// button that opens the full choice.
class _CylinderRow extends StatelessWidget {
  const _CylinderRow({required this.name, required this.onChange});

  final String name;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // One node for screen readers, so the button says which cylinder it
    // changes rather than a bare "Change".
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(Radii.r12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            Spacing.s12,
            Spacing.s4,
            Spacing.s4,
            Spacing.s4,
          ),
          child: Row(
            spacing: Spacing.s12,
            children: [
              ExcludeSemantics(
                child: Icon(SubmersionIcons.tankBackGas, color: scheme.primary),
              ),
              Expanded(
                child: Text(
                  context.l10n.unitConverter_rates_measuredOnCylinder(name),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              TextButton(
                onPressed: onChange,
                child: Text(context.l10n.unitConverter_rates_change),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
