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
        cylinderNamer: testCylinderNamer(),
        config: config,
        anchorOffset: const Offset(300, 0),
        anchorSize: const Size(40, 40),
      ),
    ),
  ),
);

/// The deco stop switch; the only one a config with just deco stops offers.
SegmentedButton<MetricDataSource> _switch(WidgetTester tester) =>
    tester.widget(find.byType(SegmentedButton<MetricDataSource>));

bool _dcEnabled(WidgetTester tester) => _switch(
  tester,
).segments.firstWhere((s) => s.value == MetricDataSource.computer).enabled;

void main() {
  // The diver's own choice stays, whichever it is, for dives that have the
  // data: showing Calc writes nothing, and the greyed-out DC takes no tap.
  for (final choice in MetricDataSource.values) {
    testWidgets('DC is greyed out and Calc shown without computer deco data, '
        'and the choice ${choice.name} stays', (tester) async {
      await tester.pumpWidget(
        _dialog(
          const ProfileLegendConfig(
            hasDecoStopCurve: true,
            hasComputerStopInfo: false,
          ),
          settings: AppSettings(defaultDecoStopSource: choice),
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
      expect(container.read(profileLegendProvider).decoStopSource, choice);
    });
  }

  testWidgets('DC is available with computer deco data', (tester) async {
    await tester.pumpWidget(
      _dialog(
        const ProfileLegendConfig(
          hasDecoStopCurve: true,
          hasComputerStopInfo: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_dcEnabled(tester), isTrue);
    expect(_switch(tester).selected, {MetricDataSource.computer});
  });

  testWidgets('DC is available when an overlaid source has deco data', (
    tester,
  ) async {
    await tester.pumpWidget(
      _dialog(
        const ProfileLegendConfig(
          hasDecoStopCurve: true,
          hasComputerStopInfo: false,
          overlays: [
            LegendOverlaySource(
              name: 'Teric',
              metrics: {},
              hasComputerStopInfo: true,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_dcEnabled(tester), isTrue);
    expect(_switch(tester).selected, {MetricDataSource.computer});
  });
}
