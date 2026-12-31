import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Settings still loading: a change waits in line, and [land] runs the line
/// on the loaded settings, as the real notifier does.
class _LoadingSettings extends MockSettingsNotifier {
  _LoadingSettings(super.initial);

  final List<SeascapeAppearance Function(SeascapeAppearance)> _queue = [];

  @override
  Future<void> setSeascapeAppearance(SeascapeAppearance appearance) async =>
      _queue.add((_) => appearance);

  @override
  Future<void> updateSeascapeAppearance(
    SeascapeAppearance Function(SeascapeAppearance current) change,
  ) async => _queue.add(change);

  void land(AppSettings loaded) {
    state = loaded;
    for (final change in _queue) {
      state = state.copyWith(
        seascapeAppearance: change(state.seascapeAppearance),
      );
    }
    _queue.clear();
  }
}

AppSettings _withLevels(List<double> depths, {double wallAngleDeg = 22}) =>
    AppSettings(
      seascapeAppearance: SeascapeAppearance(
        contourMode: SeascapeContourMode.custom,
        customLevels: [
          for (final d in depths) SeascapeContourLevel(depthMeters: d),
        ],
        wallAngleDeg: wallAngleDeg,
      ),
    );

/// The contour level rows of the terrain appearance sheet, used before the
/// diver's settings have loaded.
void main() {
  Finder field(int row) => find.byKey(ValueKey('seascapeLevelField$row'));
  Finder remove(int row) => find.byKey(ValueKey('seascapeLevelRemove$row'));

  String text(WidgetTester tester, int row) =>
      tester.widget<TextField>(field(row)).controller!.text;

  List<double> depths(MockSettingsNotifier settings) => [
    for (final level in settings.state.seascapeAppearance.customLevels)
      level.depthMeters,
  ];

  /// Opens the sheet through its route, where the keyboard inset lives.
  Future<void> openSheet(
    WidgetTester tester,
    MockSettingsNotifier settings,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => settings),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTerrainAppearanceSheet(
              context,
              isolatePaths: false,
              lakeRenderer: false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> commit(WidgetTester tester, int row, String typed) async {
    await tester.enterText(field(row), typed);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  testWidgets('a level edited and then deleted is deleted', (tester) async {
    final settings = _LoadingSettings(_withLevels([20, 30]));
    await openSheet(tester, settings);
    await tester.enterText(field(0), '27');
    await tester.tap(remove(0));
    await tester.pump();
    settings.land(_withLevels([20, 30], wallAngleDeg: 61));
    await tester.pump();

    expect(depths(settings), [30]);
    expect(settings.state.seascapeAppearance.wallAngleDeg, 61);
  });

  testWidgets('the keyboard opening leaves a second edit in its box', (
    tester,
  ) async {
    final settings = _LoadingSettings(_withLevels([20, 30]));
    await openSheet(tester, settings);
    await commit(tester, 0, '27');
    await tester.enterText(field(0), '35');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(text(tester, 0), '35');
  });

  testWidgets('settings landing with the first edit leave a second one', (
    tester,
  ) async {
    final settings = _LoadingSettings(_withLevels([20, 30]));
    await openSheet(tester, settings);
    await commit(tester, 0, '27');
    await tester.enterText(field(0), '35');
    settings.land(_withLevels([20, 30]));
    await tester.pump();
    expect(depths(settings), [27, 30]);
    expect(text(tester, 0), '35');
  });

  testWidgets('settings landing with other levels show those', (tester) async {
    final settings = _LoadingSettings(_withLevels([20, 30]));
    await openSheet(tester, settings);
    await commit(tester, 0, '27');
    settings.land(_withLevels([5, 8]));
    await tester.pump();
    expect(depths(settings), [5, 8]);
    expect(text(tester, 0), '5');
  });

  testWidgets('a level is deleted after the one above it', (tester) async {
    final settings = _LoadingSettings(_withLevels([20, 30]));
    await openSheet(tester, settings);
    await tester.tap(remove(0));
    await tester.tap(remove(1));
    await tester.pump();
    settings.land(_withLevels([20, 30]));
    await tester.pump();
    expect(depths(settings), isEmpty);
  });

  testWidgets('a level is changed after the one above it is deleted', (
    tester,
  ) async {
    final settings = _LoadingSettings(_withLevels([20, 30, 40]));
    await openSheet(tester, settings);
    await tester.tap(remove(0));
    await commit(tester, 1, '35');
    settings.land(_withLevels([20, 30, 40]));
    await tester.pump();
    expect(depths(settings), [35, 40]);
  });

  for (final row in [0, 1]) {
    testWidgets('text left in deleted row $row does not reach its twin', (
      tester,
    ) async {
      final settings = MockSettingsNotifier(_withLevels([10, 10]));
      await openSheet(tester, settings);
      await tester.enterText(field(row), '27');
      // As a screen reader does it: no pointer event, so the box still has
      // the focus, and loses it only after the row is gone.
      tester.widget<IconButton>(remove(row)).onPressed!();
      await tester.pump();
      expect(depths(settings), [10]);
    });
  }
}
