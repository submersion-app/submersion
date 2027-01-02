import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/formatters/map_time_labels.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_bars.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_player.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// How long a drag rests before the map follows it. The handles, the bars
/// and the readout follow at once.
const Duration kMapTimeDragPause = Duration(milliseconds: 200);

/// How far the slider's track starts from its edge: the radius of a
/// handle's halo, which the bars above keep to as well.
const double kMapTimeTrackInset = 24;

/// The text size past which the readout takes a line of its own.
const double _stackScale = 1.3;

/// Steps [first] to [last] of the track, both included.
typedef _Steps = ({int first, int last});

/// The Insights map's time slider (issue #6431): two handles on the diver's
/// own dive history. With the left one at the start, moving the right one
/// builds the map up; with both moved it shows a stretch of time. Play does
/// either. It narrows the map and nothing else.
class MapTimeStrip extends ConsumerStatefulWidget {
  const MapTimeStrip({super.key, this.showBars = true});

  /// False on a map too low to spare the bars' height.
  final bool showBars;

  @override
  ConsumerState<MapTimeStrip> createState() => _MapTimeStripState();
}

class _MapTimeStripState extends ConsumerState<MapTimeStrip> {
  /// What the handles show while they are moved, ahead of the map, and the
  /// track it counts the steps of: on another track they are other days.
  ({_Steps steps, MapTimeTrack track})? _pending;
  Timer? _commit;

  /// The range this strip last set, to tell its own changes from others'.
  MapTimeRange? _written;

  /// Whether Play slides a window, or builds up from the first step.
  bool _sliding = false;

  late final MapTimePlayer _player = MapTimePlayer(
    advance: _advance,
    settled: () => !ref.read(siteMapAggregatesProvider).isLoading,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  @override
  void dispose() {
    _commit?.cancel();
    _player.dispose();
    super.dispose();
  }

  MapTimeTrack? get _track => ref.read(mapTimeTrackProvider).value;

  _Steps _current(MapTimeTrack track) =>
      _pendingOn(track) ??
      track.stepsOf(ref.read(insightsMapTimeRangeProvider)) ??
      (first: 0, last: track.stepCount - 1);

  _Steps? _pendingOn(MapTimeTrack? track) =>
      _pending?.track == track ? _pending?.steps : null;

  void _write(MapTimeRange? range) {
    _written = range;
    ref.read(insightsMapTimeRangeProvider.notifier).state = range;
  }

  /// Sets the range the handles show. From then on they follow the range:
  /// the keys and a screen reader never say that a move has ended.
  void _commitPending() {
    _commit?.cancel();
    final track = _track;
    final pending = _pendingOn(track);
    if (_pending != null) setState(() => _pending = null);
    if (track == null || pending == null) return;
    _write(track.rangeOf(pending.first, pending.last));
  }

  /// Moves the handles to [next] on [track] and lets the map follow once
  /// they rest.
  void _drag(_Steps next, MapTimeTrack track) {
    _player.stop();
    setState(() => _pending = (steps: next, track: track));
    _commit?.cancel();
    _commit = Timer(kMapTimeDragPause, _commitPending);
  }

  void _allTime() {
    _player.stop();
    _commit?.cancel();
    setState(() => _pending = null);
    _write(null);
  }

  void _togglePlay() {
    if (_player.playing) {
      _player.stop();
      return;
    }
    _commitPending();
    final track = _track;
    if (track == null) return;
    final now = _current(track);
    final top = track.stepCount - 1;
    _sliding = now.first > 0;
    if (now.last == top) {
      // At the end: over again from the start, at the window's length.
      _write(track.rangeOf(0, _sliding ? top - now.first : 0));
    }
    _player.start();
  }

  bool _advance() {
    final track = _track;
    if (track == null) return false;
    final now = _current(track);
    final top = track.stepCount - 1;
    if (now.last >= top) return false;
    final last = now.last + 1;
    _write(track.rangeOf(_sliding ? now.first + 1 : now.first, last));
    return last < top;
  }

  /// Arrow keys move the focused handle a step: the platform's slider with
  /// two handles takes focus but no keys.
  KeyEventResult _onKey(FocusNode node, KeyEvent event, MapTimeTrack track) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => rtl ? -1 : 1,
      LogicalKeyboardKey.arrowLeft => rtl ? 1 : -1,
      _ => 0,
    };
    final handles = node.descendants.toList();
    final focused = handles.indexWhere((n) => n.hasPrimaryFocus);
    if (by == 0 || focused < 0 || track.stepCount < 2) {
      return KeyEventResult.ignored;
    }
    final now = _current(track);
    final next = focused == 0
        ? (first: (now.first + by).clamp(0, now.last), last: now.last)
        : (
            first: now.first,
            last: (now.last + by).clamp(now.first, track.stepCount - 1),
          );
    if (next != now) _drag(next, track);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final async = ref.watch(mapTimeTrackProvider);
    // A range set by anything but this strip (a saved view, a new filter or
    // diver) ends Play and whatever was being dragged.
    ref.listen(insightsMapTimeRangeProvider, (_, next) {
      if (next == _written) return;
      _written = next;
      _player.stop();
      _commit?.cancel();
      setState(() => _pending = null);
    });
    ref.watch(insightsMapTimeRangeProvider);

    final track = async.value;
    final Widget child;
    if (track == null) {
      child = async.hasError
          ? Row(
              children: [
                Expanded(child: Text(l10n.insights_map_time_loadFailed)),
                TextButton(
                  onPressed: () => ref.invalidate(mapDiveDaysReadProvider),
                  child: Text(l10n.diveLog_error_retry),
                ),
              ],
            )
          : const LinearProgressIndicator();
    } else if (track.isEmpty) {
      child = Text(
        l10n.insights_map_time_noDives,
        style: Theme.of(context).textTheme.bodyMedium,
      );
    } else {
      child = _controls(context, track);
    }
    return Material(
      key: const ValueKey('insights_map_time_strip'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s8,
          Spacing.s4,
          Spacing.s8,
          Spacing.s8,
        ),
        child: child,
      ),
    );
  }

  Widget _controls(BuildContext context, MapTimeTrack track) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final units = ref.watch(unitFormatterProvider);
    final steps = _current(track);
    final count = track.stepCount;
    final whole = steps.first == 0 && steps.last == count - 1;
    String label(DateTime day) => mapTimeLabel(day, track.stepSize, units);

    final total = track.totalDives;
    final readout = whole
        ? [
            l10n.diveLog_filter_presetAllTime,
            l10n.insights_map_card_dives(total),
          ]
        : [
            mapTimeStepsLabel(track, steps.first, steps.last, l10n, units),
            l10n.insights_map_time_shownOf(
              '${track.divesIn(steps.first, steps.last)}',
              '$total',
              total,
            ),
          ];

    // A handle sits on the line between two steps, so the bars it covers
    // are the ones between the handles.
    final values = RangeValues(
      steps.first.toDouble(),
      (steps.last + 1).toDouble(),
    );
    _Steps stepsAt(RangeValues v) {
      final from = v.start.round();
      final to = v.end.round();
      if (to > from) return (first: from, last: to - 1);
      // The handles met: keep the step beside the one that stayed.
      return from == steps.first
          ? (first: from, last: from)
          : (first: to - 1, last: to - 1);
    }

    final canMove = count > 1;
    final text = Text(
      readout.join(' \u2022 '),
      key: const ValueKey('insights_map_time_readout'),
      style: textTheme.bodyMedium,
    );
    final allTime = TextButton(
      key: const ValueKey('insights_map_time_allTime'),
      onPressed: whole ? null : _allTime,
      child: Text(l10n.diveLog_filter_presetAllTime),
    );
    // Large text gets the strip's whole width instead of the room the two
    // buttons leave.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > _stackScale;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stacked) text,
        Row(
          children: [
            IconButton(
              key: const ValueKey('insights_map_time_play'),
              tooltip: _player.playing
                  ? l10n.diveLog_playback_tooltip_pause
                  : l10n.diveLog_playback_tooltip_play,
              icon: Icon(_player.playing ? Icons.pause : Icons.play_arrow),
              onPressed: canMove ? _togglePlay : null,
            ),
            if (!stacked) Expanded(child: text),
            if (stacked)
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: allTime,
                ),
              )
            else
              allTime,
          ],
        ),
        if (widget.showBars)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMapTimeTrackInset),
            child: MapTimeBars(
              key: const ValueKey('insights_map_time_bars'),
              dives: track.stepDives,
              first: steps.first,
              last: steps.last,
            ),
          ),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (node, event) => _onKey(node, event, track),
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              overlayShape: const RoundSliderOverlayShape(
                overlayRadius: kMapTimeTrackInset,
              ),
              // A tick a step would smear into a line on a long track; the
              // bars show the steps.
              activeTickMarkColor: Colors.transparent,
              inactiveTickMarkColor: Colors.transparent,
            ),
            child: RangeSlider(
              key: const ValueKey('insights_map_time_slider'),
              max: count.toDouble(),
              divisions: count,
              values: values,
              semanticFormatterCallback: (v) {
                final step = v.round();
                final toStart = (v - values.start).abs();
                final toEnd = (v - values.end).abs();
                return toStart <= toEnd
                    ? l10n.insights_map_time_fromHandle(
                        label(track.stepStarts[step.clamp(0, count - 1)]),
                      )
                    : l10n.insights_map_time_toHandle(
                        label(track.stepEnd((step - 1).clamp(0, count - 1))),
                      );
              },
              onChanged: canMove
                  ? AppHaptics.of(context).rangeSlider(
                      (v) {
                        final next = stepsAt(v);
                        if (next != steps) _drag(next, track);
                      },
                      values: values,
                      max: count.toDouble(),
                      stepped: true,
                    )
                  : null,
              onChangeEnd: canMove ? (_) => _commitPending() : null,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMapTimeTrackInset),
          child: Row(
            children: [
              Expanded(
                child: Text(label(track.firstDay), style: textTheme.labelSmall),
              ),
              Expanded(
                child: Text(
                  label(track.lastDay),
                  style: textTheme.labelSmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
