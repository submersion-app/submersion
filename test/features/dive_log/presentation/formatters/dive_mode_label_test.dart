import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_mode_label.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_rule_summary.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  late AppLocalizations l10n;

  setUpAll(() {
    l10n = lookupAppLocalizations(const Locale('en'));
  });

  test('diveModeLabel returns the localized name for each mode', () {
    expect(diveModeLabel(l10n, DiveMode.oc), 'Open Circuit');
    expect(diveModeLabel(l10n, DiveMode.ccr), 'Closed Circuit Rebreather');
    expect(diveModeLabel(l10n, DiveMode.scr), 'Semi-Closed Rebreather');
    expect(diveModeLabel(l10n, DiveMode.gauge), 'Gauge');
    expect(diveModeLabel(l10n, DiveMode.freedive), 'Freedive');
    expect(diveModeLabel(l10n, DiveMode.snorkeling), 'Snorkeling');
    expect(diveModeLabel(l10n, DiveMode.unspecified), 'Unspecified');
  });

  test('other dive-mode labels and chart-preset conditions stay localized', () {
    expect(DiveMode.freedive.localizedName(l10n), 'Freedive');
    expect(DiveMode.snorkeling.localizedName(l10n), 'Snorkeling');
    expect(DiveMode.unspecified.localizedName(l10n), 'Unspecified');
    expect(chartPresetModeLabel(l10n, DiveMode.freedive), 'Freedive');
    expect(chartPresetModeLabel(l10n, DiveMode.snorkeling), 'Snorkeling');
    expect(chartPresetModeLabel(l10n, DiveMode.unspecified), 'Unspecified');
    expect(
      chartPresetRuleConditions(
        l10n,
        const ChartPresetRule(
          modes: {DiveMode.freedive, DiveMode.snorkeling, DiveMode.unspecified},
        ),
      ),
      ['Freedive', 'Snorkeling', 'Unspecified'],
    );
  });
}
