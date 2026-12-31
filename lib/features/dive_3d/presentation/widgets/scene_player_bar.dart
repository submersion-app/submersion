import 'package:flutter/widgets.dart';

import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/time_scrub_bar.dart';

/// [TimeScrubBar] wired to a [ScenePlayer]: the bar follows the player on its
/// own, so a play toggle or the timeline ending never rebuilds the page.
/// Playback waits while no bar shows it (see [ScenePlayer.attach]).
class ScenePlayerBar extends StatefulWidget {
  final ScenePlayer player;

  const ScenePlayerBar({super.key, required this.player});

  @override
  State<ScenePlayerBar> createState() => _ScenePlayerBarState();
}

class _ScenePlayerBarState extends State<ScenePlayerBar> {
  @override
  void initState() {
    super.initState();
    widget.player.attach();
  }

  @override
  void didUpdateWidget(ScenePlayerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.player == oldWidget.player) return;
    oldWidget.player.detach();
    widget.player.attach();
  }

  @override
  void dispose() {
    widget.player.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) => TimeScrubBar(
        position: player.position,
        playing: player.isPlaying,
        onPlayPause: player.togglePlay,
        onScrubStart: player.stop,
      ),
    );
  }
}
