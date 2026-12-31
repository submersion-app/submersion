import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// Play/pause/rewind-at-end driver for a scene's scrub [position]. Notifies
/// whenever [isPlaying] changes, including when the timeline reaches the end
/// and stops on its own, with no call from its owner.
///
/// Playback waits while the last bar that showed it is gone ([attach],
/// [detach]): a view that takes the timeline over from another may load
/// first, and what plays behind its spinner is lost to the diver.
class ScenePlayer extends ChangeNotifier {
  ScenePlayer({
    required TickerProvider vsync,
    required Duration duration,
    required this.position,
  }) : _controller = AnimationController(
         vsync: vsync,
         duration: duration,
         // Playback is content the diver asked for, not decoration: left at
         // the default, a reduce-motion setting runs it at 5% of [duration].
         animationBehavior: AnimationBehavior.preserve,
       ) {
    _controller
      ..addListener(() => position.value = _controller.value)
      ..addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        _playing = false;
        notifyListeners();
      });
  }

  final ValueNotifier<double> position;
  final AnimationController _controller;
  bool _playing = false;
  int _bars = 0;
  bool _disposed = false;

  /// Also true while playback waits for a bar.
  bool get isPlaying => _playing;

  /// A bar shows the timeline from now on.
  void attach() {
    _bars++;
    if (_playing && !_controller.isAnimating) {
      _controller.forward(from: position.value);
    }
  }

  /// A bar that showed the timeline is gone, maybe after its player.
  void detach() {
    _bars--;
    if (_bars == 0 && !_disposed) _controller.stop();
  }

  /// Resumes from [position], rewinding to 0 first if it is already at the
  /// end; stops if already playing.
  void togglePlay() {
    _playing = !_playing;
    if (!_playing) {
      _controller.stop();
    } else {
      _controller.forward(from: position.value >= 1.0 ? 0 : position.value);
    }
    notifyListeners();
  }

  /// Interrupts playback without resuming it, for a manual scrub.
  void stop() {
    if (!_playing) return;
    _playing = false;
    _controller.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _controller.dispose();
    super.dispose();
  }
}
