import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_gate.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_menu_row.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_legend.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Issue #5504: the chart options name the chart preset only on a chart that
/// loads the preset its dive calls for. A chart with no gate (the Dive Lab's)
/// draws whatever is loaded and offers no preset row.
void main() {
  Future<void> openOptions(WidgetTester tester, {required bool gated}) async {
    final Widget legend = DiveProfileLegend(
      config: const ProfileLegendConfig(hasTemperatureData: true),
      zoomLevel: ValueNotifier<double>(1.0),
      onZoomIn: () {},
      onZoomOut: () {},
      onResetZoom: () {},
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          chartPresetsProvider.overrideWith((ref) async => const []),
        ],
        child: gated
            ? ChartPresetGate(
                dive: Dive(id: 'a', dateTime: DateTime.utc(2026)),
                child: legend,
              )
            : legend,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More chart options'));
    await tester.pumpAndSettle();
  }

  testWidgets('a chart that picks presets offers the preset row', (
    tester,
  ) async {
    await openOptions(tester, gated: true);

    expect(find.byType(ChartPresetMenuRow), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
  });

  testWidgets('a chart with no gate offers none', (tester) async {
    await openOptions(tester, gated: false);

    expect(find.byType(ChartPresetMenuRow), findsNothing);
    expect(find.byKey(const ValueKey('chart-preset-row')), findsNothing);
  });
}
