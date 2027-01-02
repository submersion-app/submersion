import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/planner_gas_defaults_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

Widget _app(MockSettingsNotifier notifier) => ProviderScope(
  overrides: [settingsProvider.overrideWith((ref) => notifier)],
  child: const MaterialApp(
    locale: Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: PlannerGasDefaultsSection()),
  ),
);

/// Global defaults for the planner Setup accordion's Gas options (issue
/// #3552).
void main() {
  testWidgets('shows the current gas defaults', (tester) async {
    final notifier = MockSettingsNotifier(
      const AppSettings(
        plannerSacBottom: 18.0,
        plannerSacStressedFactor: 3.0,
        plannerProblemSolvingMinutes: 3,
      ),
    );
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();

    expect(find.text('18.0 L/min'), findsOneWidget);
    expect(find.text('3.0×'), findsOneWidget);
    expect(find.text('3 min'), findsOneWidget);
    expect(
      find.text(
        'Multiplier used when no Stressed RMV is entered: '
        'Bottom RMV × this factor = Stressed RMV.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('editing the bottom SAC writes through the notifier', (
    tester,
  ) async {
    final notifier = MockSettingsNotifier(
      const AppSettings(plannerSacBottom: 15.0),
    );
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bottom RMV'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '17.5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(notifier.state.plannerSacBottom, 17.5);
  });

  testWidgets('the gas switch stop is shown and entered in seconds (issue '
      '#4160)', (tester) async {
    final notifier = MockSettingsNotifier(
      const AppSettings(plannerGasSwitchStopSeconds: 60),
    );
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();

    expect(find.text('60 s'), findsOneWidget);

    await tester.tap(find.text('Gas switch stop'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '45');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(notifier.state.plannerGasSwitchStopSeconds, 45);
  });

  testWidgets('editing the buddy/RMV factor writes through the notifier', (
    tester,
  ) async {
    final notifier = MockSettingsNotifier(
      const AppSettings(plannerBuddyFactor: 2.0),
    );
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();

    await tester.tap(find.text('RMV factor'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '2.5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(notifier.state.plannerBuddyFactor, 2.5);
  });

  testWidgets('editing the problem-solving, END, and reserve defaults writes '
      'through the notifier', (tester) async {
    final notifier = MockSettingsNotifier(const AppSettings());
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();

    Future<void> edit(String label, String value) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), value);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await edit('Problem solving time', '4');
    await edit('Best mix END', '35');
    await edit('Reserve', '60');

    expect(notifier.state.plannerProblemSolvingMinutes, 4);
    expect(notifier.state.plannerBestMixEndMeters, 35);
    expect(notifier.state.plannerReservePressure, 60);
  });

  testWidgets('saving the hypercapnia bailout dialog writes its defaults', (
    tester,
  ) async {
    final notifier = MockSettingsNotifier(const AppSettings());
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Hypercapnia bailout phase'));
    await tester.tap(find.text('Hypercapnia bailout phase'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(notifier.state.plannerHypercapniaEnabled, isFalse);
    expect(notifier.state.plannerHypercapniaFactor, 4.0);
    expect(notifier.state.plannerHypercapniaMinutes, 5);
  });

  testWidgets('saving bailout residual and demand margin writes defaults', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late SettingsNotifier notifier;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) {
            notifier = SettingsNotifier.preloaded(
              ref.watch(diverSettingsRepositoryProvider),
              ref,
              settings: const AppSettings(),
              diverId: null,
            );
            return notifier;
          }),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlannerGasDefaultsSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> edit(String label, String value) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), value);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await edit('Bailout residual pressure', '60');
    await edit('Additional bailout demand margin', '15');

    expect(notifier.state.plannerBailoutResidualPressure, 60);
    expect(notifier.state.plannerBailoutDemandMarginPercent, 15);
  });

  testWidgets(
    'the "Per-O2-band deco limits" tile opens the dialog seeded with the '
    'current settings (issue #3580)',
    (tester) async {
      final notifier = MockSettingsNotifier(
        const AppSettings(
          ppO2DecoBandsEnabled: true,
          ppO2DecoBand1: 1.3,
          ppO2DecoBand2: 1.4,
          ppO2DecoBand3: 1.5,
          maxO2DepthEnabled: true,
          maxO2DepthMeters: 7.0,
        ),
      );
      await tester.pumpWidget(_app(notifier));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Per-O2-band deco limits'));
      await tester.pumpAndSettle();

      expect(find.text('1.3 bar'), findsOneWidget);
      expect(find.text('1.4 bar'), findsOneWidget);
      expect(find.text('1.5 bar'), findsOneWidget);
      expect(find.text('7.0m'), findsOneWidget);
    },
  );

  testWidgets(
    'saving the dialog writes every value through setPpO2DecoBandsConfig '
    '(issue #3580)',
    (tester) async {
      final notifier = MockSettingsNotifier(const AppSettings());
      await tester.pumpWidget(_app(notifier));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Per-O2-band deco limits'));
      await tester.pumpAndSettle();

      final bandsSwitch = find.byType(SwitchListTile).first;
      await tester.tap(bandsSwitch);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(notifier.state.ppO2DecoBandsEnabled, isTrue);
      // The three bands and the explicit depth keep their (unedited)
      // defaults, snapped onto the grid.
      expect(notifier.state.ppO2DecoBand1, const AppSettings().ppO2DecoBand1);
      expect(
        notifier.state.maxO2DepthMeters,
        const AppSettings().maxO2DepthMeters,
      );
    },
  );
}
