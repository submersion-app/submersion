import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/ccr_ascent_stages_tile.dart';

import '../../../../helpers/test_app.dart';

class _RecordingSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _RecordingSettingsNotifier(super.state);

  final saved = <List<SetpointStage>>[];

  @override
  Future<void> setCcrAscentSetpointStages(List<SetpointStage> stages) async {
    saved.add(stages);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _stages = [
  SetpointStage(depthMeters: 21, setpointBar: 1.4),
  SetpointStage(depthMeters: 6, setpointBar: 1.5),
];

Future<_RecordingSettingsNotifier> _pumpTile(
  WidgetTester tester,
  AppSettings settings,
) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notifier = _RecordingSettingsNotifier(settings);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [settingsProvider.overrideWith((ref) => notifier)],
      child: const CcrAscentStagesTile(),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

void main() {
  testWidgets('the subtitle lists the stages in the diver\'s depth unit', (
    tester,
  ) async {
    await _pumpTile(
      tester,
      const AppSettings(
        ccrAscentSetpointStages: _stages,
        depthUnit: DepthUnit.feet,
      ),
    );
    expect(find.text('Ascent setpoint switches'), findsOneWidget);
    expect(
      find.text('1.4 bar from 68.9ft, 1.5 bar from 19.7ft'),
      findsOneWidget,
    );
  });

  testWidgets('the subtitle says none when there are none', (tester) async {
    await _pumpTile(tester, const AppSettings());
    expect(
      find.text('None: the ascent keeps the setpoints above'),
      findsOneWidget,
    );
  });

  testWidgets('Save stores the rows the dialog was left with', (tester) async {
    final notifier = await _pumpTile(
      tester,
      const AppSettings(ccrAscentSetpointStages: _stages),
    );
    await tester.tap(find.byType(CcrAscentStagesTile));
    await tester.pumpAndSettle();
    expect(find.byType(CcrAscentStagesDialog), findsOneWidget);

    await tester.tap(find.text('Add switch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(CcrAscentStagesDialog), findsNothing);
    expect(notifier.saved, [
      const [..._stages, SetpointStage(depthMeters: 3, setpointBar: 1.6)],
    ]);
  });

  testWidgets('Save settles a setpoint still being typed past the limit', (
    tester,
  ) async {
    final notifier = await _pumpTile(
      tester,
      const AppSettings(ccrAscentSetpointStages: _stages),
    );
    await tester.tap(find.byType(CcrAscentStagesTile));
    await tester.pumpAndSettle();

    // The 21 m row's setpoint box, left focused: on a touch screen tapping
    // Save does not take focus from it.
    await tester.enterText(find.byType(TextField).first, '1.7');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(notifier.saved, [
      const [
        SetpointStage(depthMeters: 21, setpointBar: 1.6),
        SetpointStage(depthMeters: 6, setpointBar: 1.5),
      ],
    ]);
  });

  testWidgets('Cancel leaves the Settings as they were', (tester) async {
    final notifier = await _pumpTile(
      tester,
      const AppSettings(ccrAscentSetpointStages: _stages),
    );
    await tester.tap(find.byType(CcrAscentStagesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove switch').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(CcrAscentStagesDialog), findsNothing);
    expect(notifier.saved, isEmpty);
  });
}
