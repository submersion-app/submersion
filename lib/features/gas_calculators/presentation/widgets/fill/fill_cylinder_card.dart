import 'package:flutter/material.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_field_parsing.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_mix_row.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_number_field.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_responsive_header_row.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_section_title.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_volume_conversion.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_cylinder_picker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_content.dart';

/// Bar fill pressures never reach four digits; psi ones commonly do.
int fillPressureDigits(PressureUnit unit) => unit == PressureUnit.bar ? 3 : 4;

/// One cylinder of a fill: its pressure, its mix, optionally its volume, and
/// the cylinder it was filled in from.
class FillCylinderCard extends ConsumerStatefulWidget {
  const FillCylinderCard({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.showHelium = true,
    this.showVolume = false,
    this.info,
    this.infoTitle,
    this.footer,
  });

  final String title;
  final FillCylinderInput value;
  final ValueChanged<FillCylinderInput> onChanged;
  final bool showHelium;
  final bool showVolume;

  /// The calculator's info sheet, on the card that carries it.
  final InfoContent Function(BuildContext context)? info;
  final String? infoTitle;

  /// More fields of the same form, below the cylinder's own.
  final Widget? footer;

  @override
  ConsumerState<FillCylinderCard> createState() => _FillCylinderCardState();
}

class _FillCylinderCardState extends ConsumerState<FillCylinderCard> {
  late final TextEditingController _pressure;
  late final TextEditingController _o2;
  late final TextEditingController _he;
  late final TextEditingController _volume;

  @override
  void initState() {
    super.initState();
    final units = ref.read(unitFormatterProvider);
    final value = widget.value;
    _pressure = TextEditingController(
      text: formatRoundedForInput(
        units.convertPressure(value.pressureBar),
        pressureDecimalsFor(units.settings.pressureUnit),
      ),
    );
    _o2 = TextEditingController(text: formatDecimalForInput(value.mix.o2));
    _he = TextEditingController(text: formatDecimalForInput(value.mix.he));
    _volume = TextEditingController(
      text: formatRoundedForInput(
        litersToDisplayVolume(value.volumeLiters, units.settings),
        2,
      ),
    );
  }

  @override
  void dispose() {
    for (final c in [_pressure, _o2, _he, _volume]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Without its He field the form could not show, or clear, helium that came
  /// with a cylinder.
  FillCylinderInput _withoutHiddenHelium(FillCylinderInput value) =>
      widget.showHelium ? value : value.copyWith(mix: GasMix(o2: value.mix.o2));

  Future<void> _choose() async {
    final chosen = await pickFillCylinder(context, ref);
    if (chosen == null || !mounted) return;
    // Helium the form does not show belongs to the cylinder it came with.
    widget.onChanged(_withoutHiddenHelium(widget.value).withCylinder(chosen));
    ref.read(fillCalculatorsEpochProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final value = widget.value;
    final cylinder = value.cylinder;
    final info = widget.info;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BlenderResponsiveHeaderRow(
              leading: Row(
                children: [
                  Expanded(
                    child: BlenderSectionTitle(widget.title, bottomPadding: 0),
                  ),
                  if (info != null)
                    HeaderInfoButton(
                      title: widget.infoTitle ?? widget.title,
                      content: info,
                    ),
                ],
              ),
              trailing: TextButton.icon(
                icon: const Icon(Icons.propane_tank_outlined, size: 18),
                label: Text(l10n.gasCalculators_blender_chooseCylinder),
                onPressed: _choose,
              ),
            ),
            if (cylinder != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InputChip(
                  label: Text(
                    [
                      cylinder.name,
                      if (cylinder.workingPressureBar case final bar?)
                        units.formatPressure(bar),
                    ].join(' · '),
                  ),
                  onDeleted: () {
                    widget.onChanged(
                      _withoutHiddenHelium(value).withoutCylinder(),
                    );
                  },
                ),
              ),
            const SizedBox(height: Spacing.s8),
            if (widget.showVolume) ...[
              BlenderNumberField(
                controller: _volume,
                label:
                    '${l10n.gasCalculators_blender_cylinderVolume} '
                    '(${units.settings.volumeUnit.symbol})',
                onChanged: (text) {
                  final shown = pressureOrKeep(text);
                  if (shown == null) return; // the field shows why
                  widget.onChanged(
                    widget.value.copyWith(
                      volumeLiters: displayVolumeToLiters(
                        shown,
                        units.settings,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: Spacing.s12),
            ],
            BlenderMixRow(
              pressureSymbol: units.pressureSymbol,
              pressureMaxIntDigits: fillPressureDigits(
                units.settings.pressureUnit,
              ),
              pressureController: _pressure,
              o2Controller: _o2,
              heController: widget.showHelium ? _he : null,
              errorText: isValidGasMix(value.mix)
                  ? null
                  : l10n.gasCalculators_blender_error_invalidMix,
              onPressure: (text) {
                final shown = pressureOrKeep(text);
                if (shown == null) return; // the field shows why
                widget.onChanged(
                  widget.value.copyWith(
                    pressureBar: units.pressureToBar(shown),
                  ),
                );
              },
              onMix: () {
                final current = widget.value.mix;
                widget.onChanged(
                  widget.value.copyWith(
                    mix: GasMix(
                      o2: mixPercentOrKeep(_o2.text, current.o2),
                      // A share typed on a form without He is a nitrox.
                      he: widget.showHelium
                          ? mixPercentOrKeep(_he.text, current.he)
                          : 0,
                    ),
                  ),
                );
              },
            ),
            if (widget.footer case final footer?) ...[
              const SizedBox(height: Spacing.s12),
              footer,
            ],
          ],
        ),
      ),
    );
  }
}
