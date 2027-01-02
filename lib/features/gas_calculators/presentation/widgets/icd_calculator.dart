import 'package:flutter/material.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/info/calculator_info.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/icd_calculator_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// ICD (isobaric counterdiffusion) calculator (issue #3121).
///
/// Compares a current gas (Gas A) against a gas switched to (Gas B) and
/// assesses the switch against the rule of fifths: the nitrogen fraction
/// should not rise by more than a fifth of how much the helium fraction
/// falls. The assessment can be turned off in Settings > Decompression.
class IcdCalculator extends ConsumerWidget {
  const IcdCalculator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The clamped pair the assessment uses, so the sliders and the N2 line
    // show exactly the gases the verdict below was computed from.
    final inputs = ref.watch(icdInputsProvider);
    final warningsEnabled = ref.watch(icdWarningsEnabledProvider);
    final result = ref.watch(icdResultProvider);
    final ambientPressureBar = ref.watch(icdAmbientPressureProvider);
    final nitrogenRiseBar = ref.watch(icdNitrogenRiseBarProvider);
    final nitrogenRiseLimitBar = ref.watch(
      settingsProvider.select((s) => s.icdNitrogenRiseLimitBar),
    );
    final units = ref.watch(unitFormatterProvider);
    final suggestions = ref.watch(icdFixSuggestionsProvider);
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildGasCard(
                context,
                showInfo: true,
                textTheme: textTheme,
                colorScheme: colorScheme,
                title: context.l10n.gasCalculators_icd_gasATitle,
                gas: inputs.gasA,
                onO2Changed: (value) {
                  ref.read(icdO2AProvider.notifier).state = value;
                  final maxHe = 100.0 - value;
                  if (ref.read(icdHeAProvider) > maxHe) {
                    ref.read(icdHeAProvider.notifier).state = maxHe;
                  }
                },
                onHeChanged: (value) =>
                    ref.read(icdHeAProvider.notifier).state = value,
              ),
              const SizedBox(height: 16),
              _buildGasCard(
                context,
                textTheme: textTheme,
                colorScheme: colorScheme,
                title: context.l10n.gasCalculators_icd_gasBTitle,
                gas: inputs.gasB,
                onO2Changed: (value) {
                  ref.read(icdO2BProvider.notifier).state = value;
                  final maxHe = 100.0 - value;
                  if (ref.read(icdHeBProvider) > maxHe) {
                    ref.read(icdHeBProvider.notifier).state = maxHe;
                  }
                },
                onHeChanged: (value) =>
                    ref.read(icdHeBProvider.notifier).state = value,
              ),
              const SizedBox(height: 16),
              _buildAmbientPressure(
                context,
                ref,
                units: units,
                valueBar: ambientPressureBar,
              ),
              const SizedBox(height: 16),
              _buildResultCard(
                context,
                ref,
                textTheme: textTheme,
                colorScheme: colorScheme,
                result: result,
                nitrogenRiseBar: nitrogenRiseBar,
                nitrogenRiseLimitBar: nitrogenRiseLimitBar,
                warningsEnabled: warningsEnabled,
                suggestions: suggestions,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // Gas input card
  // ===========================================================================

  Widget _buildGasCard(
    BuildContext context, {
    required TextTheme textTheme,
    required ColorScheme colorScheme,
    required String title,
    required GasMix gas,
    required ValueChanged<double> onO2Changed,
    required ValueChanged<double> onHeChanged,
    bool showInfo = false,
  }) {
    final heMax = 100.0 - gas.o2;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (showInfo)
                  HeaderInfoButton(
                    title: context.l10n.gasCalculators_tab_icd,
                    content: (context) =>
                        calculatorInfo(context.l10n, infoUnits(context), 'icd'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _buildSliderSection(
              context,
              label: context.l10n.gasCalculators_icd_o2Percent,
              value: gas.o2,
              unit: '%',
              min: 5,
              max: 100,
              divisions: 95,
              onChanged: onO2Changed,
            ),
            const SizedBox(height: 24),
            _buildSliderSection(
              context,
              label: context.l10n.gasCalculators_icd_hePercent,
              value: gas.he,
              unit: '%',
              min: 0,
              max: heMax,
              divisions: heMax.toInt().clamp(1, 95),
              onChanged: onHeChanged,
            ),
            const SizedBox(height: 8),
            Text(
              '${context.l10n.gasCalculators_icd_n2Percent}: '
              '${gas.n2.toStringAsFixed(0)}%',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // Result card
  // ===========================================================================

  Widget _buildAmbientPressure(
    BuildContext context,
    WidgetRef ref, {
    required UnitFormatter units,
    required double valueBar,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: _buildSliderSection(
        context,
        label: context.l10n.gasCalculators_icd_ambientPressure,
        value: units.convertPressure(valueBar),
        unit: ' ${units.pressureSymbol}',
        min: units.convertPressure(1),
        max: units.convertPressure(6),
        divisions: 50,
        fractionDigits: units.settings.pressureUnit == PressureUnit.bar ? 1 : 0,
        onChanged: (pressure) =>
            ref.read(icdAmbientPressureProvider.notifier).state = units
                .pressureToBar(pressure),
      ),
    ),
  );

  Widget _buildResultCard(
    BuildContext context,
    WidgetRef ref, {
    required TextTheme textTheme,
    required ColorScheme colorScheme,
    required IcdResult result,
    required double nitrogenRiseBar,
    required double nitrogenRiseLimitBar,
    required bool warningsEnabled,
    required IcdFixSuggestions suggestions,
  }) {
    if (!warningsEnabled) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.gasCalculators_icd_disabledNotice,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final (icon, color, text) = switch (result.severity) {
      IcdSeverity.ok => (
        Icons.check_circle,
        Colors.green,
        context.l10n.gasCalculators_icd_ok,
      ),
      IcdSeverity.caution => (
        Icons.warning_amber,
        Colors.orange,
        context.l10n.gasCalculators_icd_caution,
      ),
      IcdSeverity.violation => (
        Icons.error,
        colorScheme.error,
        context.l10n.gasCalculators_icd_violation(
          formatFixedForDisplay(result.n2IncreasePercent, 1),
          formatFixedForDisplay(result.maxAllowedN2IncreasePercent, 1),
        ),
      ),
    };

    return Card(
      color: colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.gasCalculators_icd_resultTitle,
              style: textTheme.titleMedium?.copyWith(
                color: colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildNitrogenRiseAdvisory(
              context,
              colorScheme: colorScheme,
              riseBar: nitrogenRiseBar,
              limitBar: nitrogenRiseLimitBar,
            ),
            // Only a violation needs fixing; a caution already complies.
            if (result.severity == IcdSeverity.violation) ...[
              const SizedBox(height: 16),
              Text(
                context.l10n.gasCalculators_icd_suggestionsTitle,
                style: textTheme.titleSmall?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              _buildSuggestionGroup(
                context,
                ref,
                textTheme: textTheme,
                colorScheme: colorScheme,
                title: context.l10n.gasCalculators_icd_gasATitle,
                heSuggestion: suggestions.heAKeepingGasB,
                o2Suggestion: suggestions.o2AKeepingGasB,
                onApplyHe: (value) =>
                    ref.read(icdHeAProvider.notifier).state = value,
                onApplyO2: (value) =>
                    ref.read(icdO2AProvider.notifier).state = value,
              ),
              const SizedBox(height: 12),
              _buildSuggestionGroup(
                context,
                ref,
                textTheme: textTheme,
                colorScheme: colorScheme,
                title: context.l10n.gasCalculators_icd_gasBTitle,
                heSuggestion: suggestions.heBKeepingGasA,
                o2Suggestion: suggestions.o2BKeepingGasA,
                onApplyHe: (value) =>
                    ref.read(icdHeBProvider.notifier).state = value,
                onApplyO2: (value) =>
                    ref.read(icdO2BProvider.notifier).state = value,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNitrogenRiseAdvisory(
    BuildContext context, {
    required ColorScheme colorScheme,
    required double riseBar,
    required double limitBar,
  }) {
    final exceeded = riseBar > limitBar + 1e-9;
    final text = exceeded
        ? context.l10n.gasCalculators_icd_nitrogenRiseWarning(
            formatFixedForDisplay(riseBar, 2),
            formatFixedForDisplay(limitBar, 2),
          )
        : context.l10n.gasCalculators_icd_nitrogenRiseAssessment(
            formatFixedForDisplay(riseBar, 2),
            formatFixedForDisplay(limitBar, 2),
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          exceeded ? Icons.warning_amber : Icons.info_outline,
          color: exceeded ? colorScheme.error : colorScheme.onPrimaryContainer,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: exceeded
                  ? colorScheme.error
                  : colorScheme.onPrimaryContainer,
            ),
          ),
        ),
      ],
    );
  }

  // A gas's two suggestion variants (He-based, O2-based), grouped under that
  // gas's name so a diver can pick whichever gas they are free to change and
  // whichever of its properties they would rather adjust. A variant whose
  // suggested value does not actually resolve the violation once clamped
  // (see [IcdFixSuggestion.resolves]) is left out rather than offering an
  // Apply button that would not fix anything.
  Widget _buildSuggestionGroup(
    BuildContext context,
    WidgetRef ref, {
    required TextTheme textTheme,
    required ColorScheme colorScheme,
    required String title,
    required IcdFixSuggestion heSuggestion,
    required IcdFixSuggestion o2Suggestion,
    required ValueChanged<double> onApplyHe,
    required ValueChanged<double> onApplyO2,
  }) {
    final rows = [
      if (heSuggestion.resolves)
        _buildSuggestionRow(
          context,
          textTheme: textTheme,
          colorScheme: colorScheme,
          text: context.l10n.gasCalculators_icd_suggestionSetHe(
            heSuggestion.value.toStringAsFixed(0),
          ),
          onApply: () => onApplyHe(heSuggestion.value),
        ),
      if (o2Suggestion.resolves)
        _buildSuggestionRow(
          context,
          textTheme: textTheme,
          colorScheme: colorScheme,
          text: context.l10n.gasCalculators_icd_suggestionSetO2(
            o2Suggestion.value.toStringAsFixed(0),
          ),
          onApply: () => onApplyO2(o2Suggestion.value),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        for (final row in rows) ...[row, const SizedBox(height: 4)],
      ],
    );
  }

  Widget _buildSuggestionRow(
    BuildContext context, {
    required TextTheme textTheme,
    required ColorScheme colorScheme,
    required String text,
    required VoidCallback onApply,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            text,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: onApply,
          child: Text(context.l10n.gasCalculators_icd_applyButton),
        ),
      ],
    );
  }

  // ===========================================================================
  // Slider helper
  // ===========================================================================

  Widget _buildSliderSection(
    BuildContext context, {
    required String label,
    required double value,
    required String unit,
    required double min,
    required double max,
    required int divisions,
    int fractionDigits = 0,
    required ValueChanged<double> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Icon(Icons.air, size: 20, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '${value.toStringAsFixed(fractionDigits)}$unit',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          label: '$label: ${value.toStringAsFixed(fractionDigits)}$unit',
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: AppHaptics.of(
              context,
            ).slider(onChanged, min: min, max: max, stepped: true),
          ),
        ),
      ],
    );
  }
}
