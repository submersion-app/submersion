import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_field_pair.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/cylinder_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Which of the two sizes the diver typed last: a working pressure edit keeps
/// it and recomputes the other.
enum _Side { water, cuft }

/// A cylinder's water volume against its rated capacity in cubic feet, by the
/// rule the dive log shows tank sizes with (see [ratedCuftFor]).
///
/// Holds the exact values; the fields only show them rounded, so a rounded
/// figure never feeds back into a conversion.
class CylinderConverter extends ConsumerStatefulWidget {
  const CylinderConverter({super.key});

  @override
  ConsumerState<CylinderConverter> createState() => _CylinderConverterState();
}

class _CylinderConverterState extends ConsumerState<CylinderConverter> {
  final _water = TextEditingController();
  final _cuft = TextEditingController();
  final _bar = TextEditingController();
  final _psi = TextEditingController();
  var _errors = const <TextEditingController, String>{};

  /// Whether the diver has typed or picked anything. Until then the default
  /// cylinder follows the unit settings, which may load after this opens.
  bool _touched = false;

  double? _waterLiters;
  double? _ratedCuft;
  double? _workingBar;
  _Side _last = _Side.water;

  @override
  void initState() {
    super.initState();
    _applyPreset(defaultCylinder(ref.read(settingsProvider).volumeUnit));
  }

  @override
  void dispose() {
    for (final c in [_water, _cuft, _bar, _psi]) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyPreset(TankPreset preset) {
    _waterLiters = preset.volumeLiters;
    _workingBar = preset.workingPressureBar;
    _last = _Side.water;
    _errors = const {};
    _recompute(except: null);
  }

  /// Derives the size the diver did not type last, then writes every field
  /// but [except], the one being typed in.
  void _recompute({required TextEditingController? except}) {
    final bar = _workingBar;
    final usable = bar != null && bar > 0;
    if (_last == _Side.water) {
      final water = _waterLiters;
      _ratedCuft = usable && water != null ? ratedCuftFor(water, bar) : null;
    } else {
      final cuft = _ratedCuft;
      _waterLiters = usable && cuft != null ? waterLitersFor(cuft, bar) : null;
    }
    String text(double? v, int decimals) =>
        v == null ? '' : formatRoundedForInput(v, decimals);
    final values = {
      _water: text(_waterLiters, 1),
      _cuft: text(_ratedCuft, 1),
      _bar: text(bar, 1),
      _psi: text(
        bar == null ? null : PressureUnit.bar.convert(bar, PressureUnit.psi),
        0,
      ),
    };
    for (final MapEntry(key: controller, value: v) in values.entries) {
      if (controller != except) controller.text = v;
    }
    // A rewritten field now shows the value in use, so its error is gone.
    setState(
      () => _errors = {
        for (final e in _errors.entries)
          if (e.key == except) e.key: e.value,
      },
    );
  }

  /// Reads [text] typed in [field]; returns the value, null for blank, or
  /// nothing at all (and shows an error) when it cannot be read.
  ({double? value})? _read(
    TextEditingController field,
    String text, {
    bool positive = false,
  }) {
    _touched = true;
    final others = {
      for (final e in _errors.entries)
        if (e.key != field) e.key: e.value,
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
      setState(() => _errors = {...others, field: error});
      return null;
    }
    _errors = others;
    final read = readNumber(text, allowNegative: false);
    return (value: read is NumberValue ? read.value : null);
  }

  void _onWater(String text) {
    final read = _read(_water, text);
    if (read == null) return;
    _waterLiters = read.value;
    _last = _Side.water;
    _recompute(except: _water);
  }

  void _onCuft(String text) {
    final read = _read(_cuft, text);
    if (read == null) return;
    _ratedCuft = read.value;
    _last = _Side.cuft;
    _recompute(except: _cuft);
  }

  void _onBar(String text) {
    final read = _read(_bar, text, positive: true);
    if (read == null) return;
    _workingBar = read.value;
    _recompute(except: _bar);
  }

  void _onPsi(String text) {
    final read = _read(_psi, text, positive: true);
    if (read == null) return;
    final psi = read.value;
    _workingBar = psi == null
        ? null
        : PressureUnit.psi.convert(psi, PressureUnit.bar);
    _recompute(except: _psi);
  }

  /// The rated preset a typed cuft nickname was read as ("80" for an AL80),
  /// or null. Only when cuft was typed: a typed water volume is never a
  /// nickname.
  TankPreset? _readAs() {
    final cuft = _ratedCuft;
    final bar = _workingBar;
    if (_last != _Side.cuft || cuft == null || bar == null || bar <= 0) {
      return null;
    }
    return readAsPreset(cuft, bar);
  }

  /// The preset the values describe, rating included, so a nickname figure
  /// gets its own caption ([_readAs]) instead of a plain "Matches".
  TankPreset? _matched() {
    final water = _waterLiters;
    final bar = _workingBar;
    if (water == null || bar == null) return null;
    final preset = presetMatching(water, bar);
    final rated = preset?.ratedCapacityCuft;
    if (rated == null) return preset;
    final cuft = _ratedCuft;
    return cuft != null && (cuft - rated).abs() < 0.05 ? preset : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.watch(unitFormatterProvider).settings;
    ref.listen(unitFormatterProvider.select((f) => f.settings.volumeUnit), (
      previous,
      next,
    ) {
      if (!_touched && previous != next) {
        _applyPreset(defaultCylinder(next));
      }
    });
    final theme = Theme.of(context);
    final readAs = _readAs();
    final matched = readAs == null ? _matched() : null;
    final rated = readAs?.ratedCapacityCuft;
    final caption = readAs != null && rated != null
        ? l10n.unitConverter_cylinder_readAs(
            readAs.displayName,
            formatRoundedForInput(rated, 1),
          )
        : matched == null
        ? null
        : l10n.unitConverter_cylinder_matches(matched.displayName);
    final litresYours = settings.volumeUnit == VolumeUnit.liters;
    final barYours = settings.pressureUnit == PressureUnit.bar;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s8),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CylinderPicker(
          selected: readAs ?? matched,
          choices: cylinderChoices(settings.volumeUnit),
          onPreset: (preset) {
            _touched = true;
            _applyPreset(preset);
          },
        ),
        const SizedBox(height: Spacing.s16),
        ConverterFieldPair(
          first: ConverterNumberField(
            controller: _water,
            title: l10n.unitConverter_cylinder_waterVolume,
            unitLabel: VolumeUnit.liters.symbol,
            semanticLabel: l10n.unitConverter_fieldSemantics(
              l10n.unitConverter_cylinder_waterVolume,
              l10n.settings_units_volume_liters,
            ),
            isYourUnit: litresYours,
            errorText: _errors[_water],
            onChanged: _onWater,
          ),
          second: ConverterNumberField(
            controller: _cuft,
            title: l10n.unitConverter_cylinder_ratedCapacity,
            unitLabel: VolumeUnit.cubicFeet.symbol,
            semanticLabel: l10n.unitConverter_fieldSemantics(
              l10n.unitConverter_cylinder_ratedCapacity,
              l10n.settings_units_volume_cubicFeet,
            ),
            isYourUnit: !litresYours,
            errorText: _errors[_cuft],
            onChanged: _onCuft,
          ),
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s8),
            child: Text(
              caption,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: Spacing.s24),
        heading(l10n.unitConverter_cylinder_workingPressure),
        ConverterFieldPair(
          first: ConverterNumberField(
            controller: _bar,
            size: ConverterFieldSize.compact,
            unitLabel: PressureUnit.bar.symbol,
            semanticLabel: l10n.unitConverter_fieldSemantics(
              l10n.unitConverter_cylinder_workingPressure,
              l10n.settings_units_pressure_bar,
            ),
            isYourUnit: barYours,
            errorText: _errors[_bar],
            onChanged: _onBar,
          ),
          second: ConverterNumberField(
            controller: _psi,
            size: ConverterFieldSize.compact,
            unitLabel: PressureUnit.psi.symbol,
            semanticLabel: l10n.unitConverter_fieldSemantics(
              l10n.unitConverter_cylinder_workingPressure,
              l10n.settings_units_pressure_psi,
            ),
            isYourUnit: !barYours,
            errorText: _errors[_psi],
            onChanged: _onPsi,
          ),
        ),
      ],
    );
  }
}
