import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/bailout_gf_tile.dart';

import '../../../../helpers/test_app.dart';

class _SettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _SettingsNotifier(super.state);

  @override
  Future<void> setPlannerBailoutGradientFactors({
    required bool enabled,
    required int low,
    required int high,
  }) async => state = state.copyWith(
    plannerBailoutGfEnabled: enabled,
    plannerBailoutGfLow: low,
    plannerBailoutGfHigh: high,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(
  WidgetTester tester, [
  AppSettings settings = const AppSettings(),
]) async {
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => _SettingsNotifier(settings)),
      ],
      child: const BailoutGfTile(),
    ),
  );
}

void main() {
  testWidgets('starts on the normal GF and offers 100/100 as its own', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Same as the normal GF'), findsOneWidget);

    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.text('Own GF for bailout'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNWidgets(2));
    expect(find.text('GF 100/100'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(BailoutGfDialog), findsNothing);
    expect(find.text('GF 100/100'), findsOneWidget);
  });

  testWidgets('the low never passes the high', (tester) async {
    await _pump(
      tester,
      const AppSettings(
        plannerBailoutGfEnabled: true,
        plannerBailoutGfLow: 60,
        plannerBailoutGfHigh: 90,
      ),
    );
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    Slider slider(int i) =>
        tester.widgetList<Slider>(find.byType(Slider)).elementAt(i);
    slider(1).onChanged!(50);
    await tester.pumpAndSettle();
    expect((slider(0).value, slider(1).value), (50, 50));
    slider(0).onChanged!(70);
    await tester.pumpAndSettle();
    expect((slider(0).value, slider(1).value), (70, 70));
  });

  testWidgets(
    'back to the normal GF keeps the pair, and Cancel saves nothing',
    (tester) async {
      await _pump(
        tester,
        const AppSettings(
          plannerBailoutGfEnabled: true,
          plannerBailoutGfLow: 80,
          plannerBailoutGfHigh: 90,
        ),
      );
      Future<void> chooseNormalThen(String action) async {
        await tester.tap(find.byType(ListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Same as the normal GF'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }

      await chooseNormalThen('Cancel');
      expect(find.text('GF 80/90'), findsOneWidget);

      await chooseNormalThen('Save');
      expect(find.text('Same as the normal GF'), findsOneWidget);
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(BailoutGfTile)),
      ).read(settingsProvider);
      expect(
        (settings.plannerBailoutGfLow, settings.plannerBailoutGfHigh),
        (80, 90),
      );
    },
  );

  testWidgets('neither slider goes below the normal GF low', (tester) async {
    await _pump(
      tester,
      const AppSettings(
        gfLow: 60,
        plannerBailoutGfEnabled: true,
        plannerBailoutGfLow: 40,
        plannerBailoutGfHigh: 50,
      ),
    );
    // The tile shows what the bailout uses.
    expect(find.text('GF 60/60'), findsOneWidget);
    expect(find.textContaining('raised from 40/50 to 60/60'), findsOneWidget);

    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    final sliders = tester.widgetList<Slider>(find.byType(Slider));
    expect([for (final s in sliders) s.min], [60, 60]);
    expect([for (final s in sliders) s.value], [60, 60]);
    expect(find.text('Never below your normal GF Low (60).'), findsOneWidget);
    // Behind the dialog in the tile, and in the dialog.
    expect(find.textContaining('raised from 40/50'), findsNWidgets(2));

    (int, int) stored() {
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(BailoutGfTile)),
      ).read(settingsProvider);
      return (settings.plannerBailoutGfLow, settings.plannerBailoutGfHigh);
    }

    // Saved untouched, the diver's own pair is still there.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored(), (40, 50));

    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    tester.widgetList<Slider>(find.byType(Slider)).last.onChanged!(80);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored(), (60, 80));
    expect(find.textContaining('raised from'), findsNothing);
  });

  testWidgets('a normal GF low of 100 leaves the sliders nothing to choose', (
    tester,
  ) async {
    await _pump(
      tester,
      const AppSettings(gfLow: 100, gfHigh: 100, plannerBailoutGfEnabled: true),
    );
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Slider), findsNWidgets(2));
  });
}
