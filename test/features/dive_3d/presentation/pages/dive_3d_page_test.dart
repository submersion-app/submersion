import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/features/dive_3d/application/compare_providers.dart';
import 'package:submersion/features/dive_3d/application/providers.dart';
import 'package:submersion/features/dive_3d/application/tissue_providers.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_3d/presentation/renderer/axis_labels.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_hover_tooltip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_3d/domain/compare/comparison_profile.dart';
import 'package:submersion/features/dive_3d/domain/tissue/subsurface_tissue_builder.dart';
import 'package:submersion/features/dive_3d/presentation/pages/dive_3d_page.dart';
import 'package:submersion/features/dive_3d/presentation/renderer/scene_projector.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/compare_profile_3d_view.dart';
import 'package:submersion/features/dive_3d/domain/geometry/marker_layout.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/time_scrub_bar.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/tissue_hover_tooltip.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/tissue_legend.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/tissue_readout_panel.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';

import '../../../../helpers/folded_duo_window.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../widgets/scene_readout_panel_test.dart' show readoutSceneData;

List<DecoStatus> tissueStatuses() {
  final algo = BuhlmannAlgorithm();
  return algo.processProfile(
    depths: const [0, 20, 20, 20, 0],
    timestamps: const [0, 120, 600, 1200, 1400],
  );
}

List<ComparisonProfile> compareProfiles() => const [
  ComparisonProfile(
    id: 'a',
    label: 'Perdix',
    color: Color(0xFF00D4FF),
    times: [0, 60, 120],
    depths: [0, 30, 0],
    maxDepthMeters: 30,
  ),
  ComparisonProfile(
    id: 'b',
    label: 'Teric',
    color: Color(0xFFFF9500),
    times: [0, 60, 120],
    depths: [0, 31, 0],
    maxDepthMeters: 31,
  ),
];

void main() {
  Future<void> pumpPage(WidgetTester tester) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          dive3dSceneDataProvider(
            'd1',
          ).overrideWith((ref) async => readoutSceneData()),
        ],
        child: const Dive3dPage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> pumpMultiSourcePage(WidgetTester tester) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          dive3dSceneDataProvider(
            'd1',
          ).overrideWith((ref) async => readoutSceneData()),
          isMultiDataSourceDiveProvider('d1').overrideWith((ref) async => true),
          computerComparisonProfilesProvider(
            'd1',
          ).overrideWith((ref) async => compareProfiles()),
        ],
        child: const Dive3dPage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('shows scene chrome once providers resolve', (tester) async {
    await pumpPage(tester);
    expect(find.byType(TimeScrubBar), findsOneWidget);
    // Metric chips render only for metrics present in the data: the
    // fixture has depth and temperature.
    expect(find.byType(ChoiceChip), findsNWidgets(2));
  });

  testWidgets('play toggles to pause and back', (tester) async {
    await pumpPage(tester);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
  });

  testWidgets('scrubbing while playing stops playback', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.drag(find.byType(Slider), const Offset(20, 0));
    await tester.pump();

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
  });

  testWidgets('the play icon returns when the timeline ends', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.pump(const Duration(seconds: 46));

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
  });

  testWidgets('overlay menu toggles an overlay entry', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.layers));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CheckedPopupMenuItem<SceneOverlay>), findsNWidgets(5));
    // CheckedPopupMenuItem wraps its child in an IgnorePointer, so the label
    // can never be hit-tested; tap the menu item that handles the gesture.
    await tester.tap(
      find.ancestor(
        of: find.text('Temperature layers'),
        matching: find.byType(CheckedPopupMenuItem<SceneOverlay>),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Re-open: the entry started unchecked, so tapping it checked it
    // (state flipped without error).
    await tester.tap(find.byIcon(Icons.layers));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final item = tester.widget<CheckedPopupMenuItem<SceneOverlay>>(
      find.ancestor(
        of: find.text('Temperature layers'),
        matching: find.byType(CheckedPopupMenuItem<SceneOverlay>),
      ),
    );
    expect(item.checked, isTrue);
    await tester.tapAt(const Offset(5, 400)); // dismiss menu
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('overlay menu hides seascape-only overlays', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.layers));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Temperature layers'), findsOneWidget);
    expect(find.text('Contours'), findsNothing);
    expect(find.text('Steep walls'), findsNothing);
    expect(find.text('Water surface'), findsNothing);
    await tester.tapAt(const Offset(5, 400)); // dismiss menu
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('switching the coloring metric selects the tapped chip', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byType(ChoiceChip).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final chips = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .toList();
    expect(chips.last.selected, isTrue);
    expect(chips.first.selected, isFalse);

    // Let chip selection animations and any host-scheduled timers finish,
    // then unmount so nothing is pending at teardown.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('launching in tissue mode shows the tissue readout', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final statuses = tissueStatuses();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          tissueDecoStatusesProvider(
            'd1',
          ).overrideWith((ref) async => statuses),
          tissueSurfaceProvider('d1').overrideWith(
            (ref) async => SubsurfaceTissueBuilder.buildResult(
              statuses,
              colorFn: thermalColor,
            ),
          ),
          tissueRuntimeSecondsProvider('d1').overrideWith((ref) async => 1400),
        ],
        child: const Dive3dPage(diveId: 'd1', initialMode: SceneKind.tissue),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(TissueReadoutPanel), findsOneWidget);
    // The legend that explains how to read the graph is shown.
    expect(find.byType(TissueLegend), findsOneWidget);
    expect(find.text('On-gassing'), findsOneWidget);
    // The tissue view stands alone: no scene switcher back to the profile
    // scenes.
    expect(find.text('Tissues'), findsNothing);
    expect(find.text('Dive'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('profile-launched 3D view offers no Tissues segment', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('Tissues'), findsNothing);
  });

  testWidgets('hovering the tissue surface shows the value tooltip', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final statuses = tissueStatuses();
    final result = SubsurfaceTissueBuilder.buildResult(
      statuses,
      colorFn: thermalColor,
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          tissueDecoStatusesProvider(
            'd1',
          ).overrideWith((ref) async => statuses),
          tissueSurfaceProvider('d1').overrideWith((ref) async => result),
          tissueRuntimeSecondsProvider('d1').overrideWith((ref) async => 1400),
        ],
        child: const Dive3dPage(diveId: 'd1', initialMode: SceneKind.tissue),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Hover a real surface vertex: project it at the default camera.
    final vp = find.byType(Dive3dInteractiveViewport);
    final size = tester.getSize(vp);
    final origin = tester.getTopLeft(vp);
    final projector = SceneProjector(size: size, bounds: result.scene.bounds);
    final (x, y, z) = result.grid.positionAt(result.grid.columns ~/ 2, 8);
    final target = origin + projector.project(x, y, z);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(target);
    await tester.pump();

    expect(find.byType(TissueHoverTooltip), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Computers segment is hidden for a single-source dive', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          dive3dSceneDataProvider(
            'd1',
          ).overrideWith((ref) async => readoutSceneData()),
          isMultiDataSourceDiveProvider(
            'd1',
          ).overrideWith((ref) async => false),
        ],
        child: const Dive3dPage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Computers'), findsNothing);
  });

  testWidgets('Computers segment opens the compare view for multi-source', (
    tester,
  ) async {
    await pumpMultiSourcePage(tester);

    expect(find.text('Computers'), findsOneWidget);
    await tester.tap(find.text('Computers'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(CompareProfile3dView), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('leaving the dive scene stops its playback', (tester) async {
    await pumpMultiSourcePage(tester);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.tap(find.text('Computers'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Dive'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('initialMode computers starts on the compare view', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          isMultiDataSourceDiveProvider('d1').overrideWith((ref) async => true),
          computerComparisonProfilesProvider(
            'd1',
          ).overrideWith((ref) async => compareProfiles()),
        ],
        child: const Dive3dPage(diveId: 'd1', initialMode: SceneKind.computers),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(CompareProfile3dView), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'Z menu lists None plus Z-capable metrics, temperature is the default',
    (tester) async {
      await pumpPage(tester);
      expect(find.text('Z axis: Temp'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dive3dZAxisMenu')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CheckedPopupMenuItem<String>), findsNWidgets(2));
      // The label sits inside CheckedPopupMenuItem's IgnorePointer.
      await tester.tap(
        find.ancestor(
          of: find.text('None'),
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Z axis: None'), findsOneWidget);
    },
  );

  testWidgets(
    'overlay defaults: ceiling, markers, shadows on; strata, curtain off',
    (tester) async {
      await pumpPage(tester);
      await tester.tap(find.byIcon(Icons.layers));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      bool checked(String label) => tester
          .widget<CheckedPopupMenuItem<SceneOverlay>>(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(CheckedPopupMenuItem<SceneOverlay>),
            ),
          )
          .checked;
      expect(checked('Deco ceiling'), isTrue);
      expect(checked('Markers'), isTrue);
      expect(checked('Wall shadows'), isTrue);
      expect(checked('Temperature layers'), isFalse);
      expect(checked('Depth curtain'), isFalse);
    },
  );

  testWidgets('viewport is framed with pose presets and unit-aware titles', (
    tester,
  ) async {
    await pumpPage(tester);
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.chromeMode, SceneChromeMode.framed);
    expect(viewport.showPosePresets, isTrue);
    final titles = viewport.axisLabels!.labels
        .where((l) => l.kind == AxisLabelKind.title)
        .map((l) => l.text)
        .toList();
    expect(titles, ['Depth (m)', 'Run time (min)', 'Temp (°C)']);
  });

  testWidgets('imperial settings relabel the axes', (tester) async {
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        const AppSettings(
          depthUnit: DepthUnit.feet,
          temperatureUnit: TemperatureUnit.fahrenheit,
        ),
      ),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          dive3dSceneDataProvider(
            'd1',
          ).overrideWith((ref) async => readoutSceneData()),
        ],
        child: const Dive3dPage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    final titles = viewport.axisLabels!.labels
        .where((l) => l.kind == AxisLabelKind.title)
        .map((l) => l.text)
        .toList();
    expect(titles, ['Depth (ft)', 'Run time (min)', 'Temp (°F)']);
  });

  testWidgets('hovering the path shows the dive tooltip', (tester) async {
    await pumpPage(tester);
    final viewportFinder = find.byType(Dive3dInteractiveViewport);
    final viewport = tester.widget<Dive3dInteractiveViewport>(viewportFinder);
    final path = viewport.scene.scrubPath!;
    final projector = SceneProjector(
      size: tester.getSize(viewportFinder),
      bounds: viewport.scene.bounds,
    );
    final target =
        tester.getTopLeft(viewportFinder) +
        projector.project(path.xs[1], path.ys[1], path.zs![1]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(target);
    await tester.pump();
    expect(find.byType(DiveHoverTooltip), findsOneWidget);
    expect(find.text('1:40'), findsOneWidget); // sample 1 of 2 = t = 100 s
  });

  testWidgets('a marker readout taller than the window scrolls', (
    tester,
  ) async {
    await pumpPage(tester);
    useFoldedDuoLandscape(tester);
    // Large text, as a readout with every sensor a dive can have.
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    // The page itself is not laid out for text this large.
    tester.takeException();

    tester
        .widget<Dive3dInteractiveViewport>(
          find.byType(Dive3dInteractiveViewport),
        )
        .onMarkerTap!(
      const SceneMarker(
        kind: SceneMarkerKind.gasSwitch,
        refId: null,
        label: 'Marker',
        x: 0,
        y: 0,
        timestampSeconds: 60,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final values = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(Text),
    );
    await expectCanReach(tester, values.last);
  });
}
