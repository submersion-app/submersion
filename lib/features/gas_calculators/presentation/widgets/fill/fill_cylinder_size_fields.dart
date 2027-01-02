import 'package:flutter/material.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/csv/codec/tank_capacity.dart'
    show assumedWorkingPressureBar;
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_field_parsing.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_number_field.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_field_pair.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The size of a cylinder in a fill.
///
/// In liters it is the water volume. In cubic feet it is the rated capacity,
/// as everywhere else in the app, which says nothing without the pressure it
/// is rated at, so that is a field too.
class FillCylinderSizeFields extends ConsumerStatefulWidget {
  const FillCylinderSizeFields({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final FillCylinderInput value;
  final ValueChanged<FillCylinderInput> onChanged;

  @override
  ConsumerState<FillCylinderSizeFields> createState() =>
      _FillCylinderSizeFieldsState();
}

class _FillCylinderSizeFieldsState
    extends ConsumerState<FillCylinderSizeFields> {
  late final TextEditingController _size;
  late final TextEditingController _rating;

  @override
  void initState() {
    super.initState();
    final units = ref.read(unitFormatterProvider);
    final value = widget.value;
    // A known water volume without a rating is sized with the one the
    // logbook assumes, and shows it.
    final rating =
        value.workingPressureBar ??
        (value.volumeLiters > 0 ? assumedWorkingPressureBar : null);
    _size = TextEditingController(
      text: _isMetric(units)
          ? formatRoundedForInput(value.volumeLiters, 2)
          : _capacityText(value, rating),
    );
    _rating = TextEditingController(
      text: rating == null
          ? ''
          : formatRoundedForInput(
              units.convertPressure(rating),
              pressureDecimalsFor(units.settings.pressureUnit),
            ),
    );
  }

  @override
  void dispose() {
    _size.dispose();
    _rating.dispose();
    super.dispose();
  }

  static bool _isMetric(UnitFormatter units) =>
      units.settings.volumeUnit == VolumeUnit.liters;

  /// The capacity as typed, else worked out from the water volume.
  static String _capacityText(FillCylinderInput value, double? ratingBar) {
    final cuft =
        value.ratedCuft ??
        (ratingBar != null && value.volumeLiters > 0
            ? ratedCuftFor(value.volumeLiters, ratingBar)
            : null);
    return cuft == null ? '' : formatRoundedForInput(cuft, 1);
  }

  /// The rating on screen in bar, null while there is none to read.
  double? _ratingBar(UnitFormatter units) {
    final shown = pressureOrKeep(_rating.text);
    return shown == null || shown <= 0 ? null : units.pressureToBar(shown);
  }

  void _onVolume(String text) {
    final liters = pressureOrKeep(text);
    if (liters == null) return; // the field shows why
    widget.onChanged(widget.value.copyWith(volumeLiters: liters));
  }

  void _onCapacity(String text, UnitFormatter units) {
    final cuft = pressureOrKeep(text);
    if (cuft == null) return; // the field shows why
    widget.onChanged(widget.value.withCapacity(cuft, _ratingBar(units)));
  }

  void _onRating(String text, UnitFormatter units) {
    if (pressureOrKeep(text) == null) return; // the field shows why
    final bar = _ratingBar(units);
    final changed = widget.value.withWorkingPressure(bar);
    // The water volume is what is known, so the capacity shown follows.
    if (changed.ratedCuft == null && bar != null) {
      _size.text = _capacityText(changed, bar);
    }
    widget.onChanged(changed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final value = widget.value;
    if (_isMetric(units)) {
      return BlenderNumberField(
        controller: _size,
        label:
            '${l10n.gasCalculators_blender_cylinderVolume} '
            '(${units.volumeSymbol})',
        onChanged: _onVolume,
      );
    }
    return RmvFieldPair(
      first: BlenderNumberField(
        controller: _size,
        label:
            '${l10n.unitConverter_cylinder_ratedCapacity} '
            '(${units.volumeSymbol})',
        onChanged: (text) => _onCapacity(text, units),
      ),
      second: BlenderNumberField(
        controller: _rating,
        label:
            '${l10n.unitConverter_cylinder_workingPressure} '
            '(${units.pressureSymbol})',
        maxIntDigits: units.settings.pressureUnit == PressureUnit.bar ? 3 : 4,
        sharedErrorText:
            (value.ratedCuft ?? 0) > 0 && value.workingPressureBar == null
            ? l10n.trips_cylinders_edit_errorNeedsPressure
            : null,
        onChanged: (text) => _onRating(text, units),
      ),
    );
  }
}
