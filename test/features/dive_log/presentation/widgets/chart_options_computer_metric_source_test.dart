import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/chart_options_dialog.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_legend_config.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/cylinder_namer_fixture.dart';

class _StubSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _StubSettingsNotifier([super.state = const AppSettings()]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _dialog(
  ProfileLegendConfig config, {
  AppSettings settings = const AppSettings(),
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWith((ref) => _StubSettingsNotifier(settings)),
  ],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ChartOptionsDialog(
        config: config,
        cylinderNamer: testCylinderNamer(),
        anchorOffset: const Offset(300, 0),
        anchorSize: const Size(40, 40),
      ),
    ),
  ),
);

/// A config offering only [metric]'s row, so its switch is the only one.
ProfileLegendConfig _config(
  ComputerMetric metric, {
  Set<ComputerMetric>? recorded,
  List<LegendOverlaySource> overlays = const [],
}) => ProfileLegendConfig(
  hasNdlData: metric == ComputerMetric.ndl,
  hasTtsData: metric == ComputerMetric.tts,
  hasCnsData: metric == ComputerMetric.cns,
  hasGtrData: metric == ComputerMetric.gtr,
  recordedComputerMetrics: recorded,
  overlays: overlays,
);

AppSettings _settingsWith(ComputerMetric metric, MetricDataSource choice) =>
    switch (metric) {
      ComputerMetric.ndl => AppSettings(defaultNdlSource: choice),
      ComputerMetric.tts => AppSettings(defaultTtsSource: choice),
      ComputerMetric.cns => AppSettings(defaultCnsSource: choice),
      ComputerMetric.gtr => AppSettings(defaultGtrSource: choice),
    };

MetricDataSource _chosen(ProfileLegendState state, ComputerMetric metric) =>
    switch (metric) {
      ComputerMetric.ndl => state.ndlSource,
      ComputerMetric.tts => state.ttsSource,
      ComputerMetric.cns => state.cnsSource,
      ComputerMetric.gtr => state.gtrSource,
    };

SegmentedButton<MetricDataSource> _switch(WidgetTester tester) =>
    tester.widget(find.byType(SegmentedButton<MetricDataSource>));

bool _dcEnabled(WidgetTester tester) => _switch(
  tester,
).segments.firstWhere((s) => s.value == MetricDataSource.computer).enabled;

void main() {
  for (final metric in ComputerMetric.values) {
    group(metric.name, () {
      for (final choice in MetricDataSource.values) {
        testWidgets('DC is greyed out and Calc shown when the computer '
            'recorded none, and the choice ${choice.name} stays', (
          tester,
        ) async {
          await tester.pumpWidget(
            _dialog(
              _config(metric, recorded: const {}),
              settings: _settingsWith(metric, choice),
            ),
          );
          await tester.pumpAndSettle();

          expect(_dcEnabled(tester), isFalse);
          expect(_switch(tester).selected, {MetricDataSource.calculated});

          await tester.tap(find.text('DC'));
          await tester.pumpAndSettle();
          final container = ProviderScope.containerOf(
            tester.element(find.byType(ChartOptionsDialog)),
          );
          expect(
            _chosen(container.read(profileLegendProvider), metric),
            choice,
          );
        });
      }

      testWidgets('DC is available when the computer recorded it', (
        tester,
      ) async {
        await tester.pumpWidget(_dialog(_config(metric, recorded: {metric})));
        await tester.pumpAndSettle();

        expect(_dcEnabled(tester), isTrue);
        expect(_switch(tester).selected, {MetricDataSource.computer});
      });

      testWidgets('DC is available when an overlaid computer recorded it', (
        tester,
      ) async {
        await tester.pumpWidget(
          _dialog(
            _config(
              metric,
              recorded: const {},
              overlays: [
                LegendOverlaySource(
                  name: 'Teric',
                  metrics: const {},
                  recordedComputerMetrics: {metric},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(_dcEnabled(tester), isTrue);
        expect(_switch(tester).selected, {MetricDataSource.computer});
      });
    });
  }
}
