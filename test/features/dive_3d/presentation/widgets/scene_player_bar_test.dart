import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';

import '../../../../helpers/test_app.dart';

void main() {
  ScenePlayer buildPlayer(WidgetTester tester) {
    final position = ValueNotifier<double>(0);
    addTearDown(position.dispose);
    final player = ScenePlayer(
      vsync: tester,
      duration: const Duration(seconds: 10),
      position: position,
    );
    addTearDown(player.dispose);
    return player;
  }

  testWidgets('follows the player without rebuilding its parent', (
    tester,
  ) async {
    final player = buildPlayer(tester);
    var parentBuilds = 0;
    await tester.pumpWidget(
      testApp(
        child: Builder(
          builder: (context) {
            parentBuilds++;
            return ScenePlayerBar(player: player);
          },
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.pump(const Duration(seconds: 11));
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(parentBuilds, 1);
  });

  testWidgets('playback waits while no bar shows it, and goes on from there', (
    tester,
  ) async {
    final player = buildPlayer(tester);
    Future<void> show(Widget child) => tester.pumpWidget(testApp(child: child));
    await show(ScenePlayerBar(player: player));
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(player.position.value, closeTo(0.2, 0.001));

    // Another view loads behind a spinner for longer than the timeline.
    await show(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
    expect(player.position.value, closeTo(0.2, 0.001));

    await show(ScenePlayerBar(player: player));
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(player.position.value, closeTo(0.3, 0.01));
    player.stop();
  });

  testWidgets('playback runs on from one bar to the next', (tester) async {
    final player = buildPlayer(tester);
    Future<void> show(Key key) => tester.pumpWidget(
      testApp(
        child: ScenePlayerBar(key: key, player: player),
      ),
    );
    await show(const ValueKey('first'));
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await show(const ValueKey('second'));
    await tester.pump(const Duration(seconds: 2));
    expect(player.position.value, closeTo(0.4, 0.001));
    player.stop();
  });

  testWidgets('a paused timeline stays paused when its bar comes back', (
    tester,
  ) async {
    final player = buildPlayer(tester);
    player.position.value = 0.5;
    for (final child in [
      ScenePlayerBar(player: player),
      const SizedBox.shrink(),
      ScenePlayerBar(player: player),
    ]) {
      await tester.pumpWidget(testApp(child: child));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(player.isPlaying, isFalse);
    expect(player.position.value, 0.5);
  });

  testWidgets('a bar may go after its player, and follow another', (
    tester,
  ) async {
    final other = buildPlayer(tester);
    final position = ValueNotifier<double>(0);
    addTearDown(position.dispose);
    final gone = ScenePlayer(
      vsync: tester,
      duration: const Duration(seconds: 10),
      position: position,
    );
    await tester.pumpWidget(testApp(child: ScenePlayerBar(player: gone)));
    gone.dispose();
    await tester.pumpWidget(testApp(child: ScenePlayerBar(player: other)));
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(other.position.value, closeTo(0.1, 0.001));
    await tester.pumpWidget(testApp(child: const SizedBox.shrink()));
    await tester.pump(const Duration(seconds: 1));
    expect(other.position.value, closeTo(0.1, 0.001));
  });

  testWidgets('scrubbing stops playback', (tester) async {
    final player = buildPlayer(tester);
    await tester.pumpWidget(testApp(child: ScenePlayerBar(player: player)));

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(player.isPlaying, isTrue);

    await tester.drag(find.byType(Slider), const Offset(20, 0));
    await tester.pump();

    expect(player.isPlaying, isFalse);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
  });
}
