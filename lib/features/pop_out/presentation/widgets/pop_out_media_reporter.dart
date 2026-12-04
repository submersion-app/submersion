import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_host.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_providers.dart';

/// Tells the profile pop-out what the media viewer shows (issue #5339): the
/// shown item's dive and its moment on that dive, which follows a video's
/// playback a second at a time, as the viewer's corner mini profile does.
///
/// Reports only while its route is the top one. Covered (another viewer
/// pushed over it) or closing, it ends its moment, so the pop-out goes back
/// to the main window's dive; uncovered, it reports again. Adds nothing to
/// [child].
class PopOutMediaReporter extends ConsumerStatefulWidget {
  const PopOutMediaReporter({
    super.key,
    required this.diveId,
    required this.momentSeconds,
    this.maxSeconds,
    this.playback,
    this.position,
    required this.child,
  }) : assert(
         playback == null || position != null,
         'position is required with playback',
       );

  /// The shown item's dive, or null for an item with no dive.
  final String? diveId;

  /// The second into the dive the item was taken (a video: its start), or
  /// null when it has no moment on the dive.
  final int? momentSeconds;

  /// The dive's profile length in seconds: a clip that runs on past the
  /// dive stops there. Null when unknown.
  final int? maxSeconds;

  /// Ticks with a video's playback; null for a photo.
  final Listenable? playback;

  /// The playback position, read on each [playback] tick.
  final Duration Function()? position;

  final Widget child;

  @override
  ConsumerState<PopOutMediaReporter> createState() =>
      _PopOutMediaReporterState();
}

class _PopOutMediaReporterState extends ConsumerState<PopOutMediaReporter> {
  /// Null where pop-outs are unavailable. Read once: a ref cannot be used
  /// in dispose, where the moment ends.
  PopOutHost? _host;

  /// Whether this route was the top one when last looked at.
  bool _wasCurrent = false;

  /// What went out last, while a moment is shown; null once it ended.
  ({String? diveId, int? second})? _reported;

  @override
  void initState() {
    super.initState();
    if (ref.read(popOutAvailableProvider)) {
      _host = ref.read(popOutHostNotifierProvider.notifier);
    }
    widget.playback?.addListener(_report);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && !_wasCurrent) _afterFrame(_report);
    if (!current && _wasCurrent) _afterFrame(_end);
    _wasCurrent = current;
  }

  @override
  void didUpdateWidget(PopOutMediaReporter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback?.removeListener(_report);
      widget.playback?.addListener(_report);
    }
    _afterFrame(_report);
  }

  @override
  void dispose() {
    widget.playback?.removeListener(_report);
    // After the frame: the host writes a provider, which must not change
    // while the tree is being torn down.
    final host = _host;
    if (host != null && _reported != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _endOn(host));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  void _afterFrame(void Function() action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });

  /// The second into the dive shown now.
  int? get _second {
    final moment = widget.momentSeconds;
    if (moment == null) return null;
    final position = widget.playback == null ? null : widget.position;
    final second = moment + (position?.call().inMilliseconds ?? 0) ~/ 1000;
    final max = widget.maxSeconds;
    if (second < 0) return 0;
    return max != null && second > max ? max : second;
  }

  void _report() {
    final host = _host;
    if (host == null || !_wasCurrent) return;
    final value = (diveId: widget.diveId, second: _second);
    if (value == _reported) return;
    _reported = value;
    host.showMediaMoment(value.diveId, value.second);
  }

  void _end() {
    final host = _host;
    if (host == null || _reported == null) return;
    _reported = null;
    _endOn(host);
  }

  static void _endOn(PopOutHost host) {
    try {
      host.endMediaMoment();
    } on StateError {
      // The app or a test tore the provider scope down first: there is no
      // pop-out left to tell.
    }
  }
}
