import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart' show visibleForTesting;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    show MediaType;
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// Whether a card's run the batch waited for looked at all of the dive the
/// batch would: it ran to its end, and left nothing out the batch would
/// have fetched ([onDeviceOnly] is the batch's choice).
@visibleForTesting
bool cardRunCoversDive(
  DiveSpeciesRunState? ended, {
  required bool onDeviceOnly,
}) =>
    ended != null &&
    ended.phase == DiveRunPhase.finished &&
    (onDeviceOnly || ended.summary.notOnDevice == 0);

/// What a batch needs to carry on after a restart: every dive it planned,
/// how many of them are finished, and the choices it runs with. [dives] is
/// the same list for the whole batch, so a store can write it once and then
/// only [done] (issue #5127): a logbook of 15,000 dives is not written out
/// again before every dive.
typedef SpeciesBatchRemaining = ({
  List<PlannedDive> dives,
  int done,
  bool onDeviceOnly,
  bool fresh,
  bool discardDownloads,
});

/// Find species over many dives (issue #5127): a selection, a trip or the
/// whole logbook.
///
/// It hands one dive at a time to the dives' own run ([DiveSpeciesRun]),
/// so that run's state never holds more than the dive in progress and a
/// dive the diver starts from its card meanwhile runs in its turn, ahead
/// of the batch's next. Every dive applies right after its run, as a card's
/// run does, but all under one History operation: one entry for the whole
/// batch, while each apply holds the change log only as long as one dive's.
///
/// Lives for the app session, like the dives' run.
class SpeciesBatchRun extends StateNotifier<SpeciesBatchRunState?> {
  SpeciesBatchRun({
    required DiveSpeciesRun Function() runs,
    required int Function() databaseGeneration,
    required Future<bool> Function(String operationId) isReverted,
    required String Function() newOperationId,
    Future<void> Function(SpeciesBatchRemaining? remaining)? remember,
  }) : _runs = runs,
       _remember = remember,
       _generation = databaseGeneration,
       _isReverted = isReverted,
       _newOperationId = newOperationId,
       super(null);

  final DiveSpeciesRun Function() _runs;
  final int Function() _generation;
  final Future<bool> Function(String operationId) _isReverted;
  final String Function() _newOperationId;

  /// Keeps the dives not finished before each dive, so a batch the app was
  /// closed in can carry on at the next start; null once it ended.
  final Future<void> Function(SpeciesBatchRemaining? remaining)? _remember;

  final _log = LoggerService.forClass(SpeciesBatchRun);
  final _pending = Queue<PlannedDive>();

  /// Every dive the batch planned, kept as one list for [_remember].
  List<PlannedDive> _planned = const [];

  /// How many steps each dive still waits for: two for a dive whose
  /// photos and videos run in separate passes (issue #5406).
  final _pendingIds = <String, int>{};

  /// Dives whose photos are done and whose videos wait for the second
  /// pass: no longer waiting their turn for the diver, whose card shows
  /// the photos' result and can start a run of its own meanwhile.
  final _onlyVideosLeft = <String>{};

  /// Dives a run started from their card looked at whole, photos and
  /// videos: the batch's later step for them is passed over, not run twice.
  final _doneByCard = <String>{};
  var _onDeviceOnly = false;
  var _discardDownloads = false;
  var _fresh = false;
  var _cancelled = false;
  var _disposed = false;
  Future<void> _done = Future.value();

  /// The History operation the batch files under, chosen at its start.
  String _operationId = '';

  /// Whether the batch started the dive in progress itself, rather than
  /// waiting for a run the diver started from that dive's card.
  var _startedCurrent = false;

  /// Completes when the batch running now ends; at once with none.
  Future<void> get done => _done;

  /// Whether [diveId] waits its turn in the batch.
  bool isPending(String diveId) =>
      _pendingIds.containsKey(diveId) && !_onlyVideosLeft.contains(diveId);

  void _clearPending() {
    _pending.clear();
    _pendingIds.clear();
    _onlyVideosLeft.clear();
    _doneByCard.clear();
  }

  /// Starts a batch over [plan]'s dives, in order. [onDeviceOnly] leaves
  /// out media whose original is not on this device. Refused (false) while
  /// another batch runs: its dives and its download choice stay as they
  /// were.
  ///
  /// [fresh] looks at every photo and video again from the start, as Check
  /// again does on one dive: dismissed suggestions come back and nothing is
  /// tagged on its own.
  ///
  /// [discardDownloads] deletes again what it downloaded only to look, once
  /// each photo or video was looked at.
  bool start(
    SpeciesBatchPlan plan, {
    bool onDeviceOnly = false,
    bool fresh = false,
    bool discardDownloads = false,
  }) {
    if (_disposed || (state?.isActive ?? false)) return false;
    _fresh = fresh;
    // Photos of every dive first, then the videos (issue #5406). The steps
    // are what is kept for a restart, so one carries on in the same pass.
    final steps = speciesBatchSteps(plan.dives);
    _planned = identical(steps, plan.dives)
        ? List.unmodifiable(plan.dives)
        : List.unmodifiable(steps);
    _clearPending();
    _pending.addAll(_planned);
    for (final d in _planned) {
      _pendingIds.update(d.diveId, (n) => n + 1, ifAbsent: () => 1);
    }
    _onDeviceOnly = onDeviceOnly;
    _discardDownloads = discardDownloads;
    _cancelled = false;
    state = SpeciesBatchRunState(
      // Dives, not steps: a dive whose photos and videos run in separate
      // passes is one dive to the diver.
      diveCount: _pendingIds.length,
      itemsPlanned: plan.items,
    );
    _done = _drain(_generation());
    return true;
  }

  /// Stops after the item in progress; the dives not reached are dropped.
  /// What was tagged so far stays, in the batch's entry. A run the diver
  /// started from a dive's card is theirs: it is not stopped.
  void cancel() {
    if (!(state?.isActive ?? false)) return;
    _cancelled = true;
    _clearPending();
    // Shown at once: the dives that waited their turn no longer do, and
    // the progress says it is stopping.
    _set(state!.copyWith(stopping: true));
    final current = state?.currentDiveId;
    if (current != null && _startedCurrent) _runs().cancel(current);
  }

  /// Carries on after the device cooled down or a background pause.
  void resume() {
    final current = state?.currentDiveId;
    if (current != null) _runs().resume(current);
  }

  @override
  void dispose() {
    _disposed = true;
    _clearPending();
    super.dispose();
  }

  /// The operation to file a dive's tags under, asked right before they are
  /// applied: never one the diver has undone meanwhile, nor one whose state
  /// cannot be read.
  Future<String> _operationForApply() async {
    try {
      if (await _isReverted(_operationId)) _operationId = _newOperationId();
    } on Object catch (e) {
      // Unknown counts as undone, as the scope reads it: the rest of the
      // batch goes to a new entry rather than one that may be undone.
      _log.debug('Could not read whether the run was undone', error: e);
      _operationId = _newOperationId();
    }
    return _operationId;
  }

  /// [_drainDives], ended whatever it throws: a batch left running would
  /// keep its strip on every page and refuse every new run until the app
  /// restarts. What failed is not kept for a restart, where it would fail
  /// again.
  Future<void> _drain(int generation) async {
    try {
      await _drainDives(generation);
    } on Object catch (e, stack) {
      _log.error(
        'Find species over many dives stopped',
        error: e,
        stackTrace: stack,
      );
      _clearPending();
      _startedCurrent = false;
      await _keep();
      if (_disposed) return;
      final s = state;
      if (s != null && s.isActive) {
        _set(
          s.copyWith(
            phase: SpeciesBatchPhase.cancelled,
            currentDiveId: () => null,
          ),
        );
      }
    }
  }

  /// Whether a run started from [dive]'s card after its photo step looked
  /// at the whole dive: the batch forgets the run of its own photo step, so
  /// a finished run kept for the dive now is the card's. Starting the video
  /// step would replace it and look at the videos again.
  bool _cardRanSince(PlannedDive dive) =>
      dive.only == MediaType.video &&
      cardRunCoversDive(
        _runs().stateOf(dive.diveId),
        onDeviceOnly: _onDeviceOnly,
      );

  Future<void> _drainDives(int generation) async {
    _operationId = _newOperationId();
    var stopped = false;
    while (_pending.isNotEmpty && !_cancelled && !_disposed) {
      if (_generation() != generation) {
        stopped = true;
        break;
      }
      await _keep(done: _planned.length - _pending.length);
      if (_disposed) return;
      if (_cancelled || _pending.isEmpty) break;
      final dive = _pending.removeFirst();
      // A dive with photos and videos waits again for its videos' step.
      final left = (_pendingIds[dive.diveId] ?? 1) - 1;
      if (left > 0) {
        _pendingIds[dive.diveId] = left;
        // In progress now, then only its videos are left for the second
        // pass: not waiting its turn, as no dive in progress is.
        _onlyVideosLeft.add(dive.diveId);
      } else {
        _pendingIds.remove(dive.diveId);
        _onlyVideosLeft.remove(dive.diveId);
      }
      if (left == 0 &&
          (_doneByCard.remove(dive.diveId) || _cardRanSince(dive))) {
        // Its card's run looked at these too, and counted them.
        final s = state!;
        _set(
          s.copyWith(
            divesDone: s.divesDone + 1,
            itemsPlanned: s.itemsPlanned - dive.items,
          ),
        );
        continue;
      }
      _set(
        state!.copyWith(
          currentDiveId: () => dive.diveId,
          currentPlanned: dive.items,
        ),
      );
      final runs = _runs();
      // A dive whose card run is queued or going keeps that run, which
      // applies by itself; it is waited for, never run twice, and its
      // result stays on the card.
      _startedCurrent = !runs.isQueuedOrRunning(dive.diveId);
      await runs.start(
        dive.diveId,
        fresh: _fresh,
        onDeviceOnly: _onDeviceOnly,
        discardDownloads: _discardDownloads,
        operationId: _operationForApply,
        only: dive.only,
      );
      if (_disposed) return;
      var ended = runs.stateOf(dive.diveId);
      final cardCovered =
          !_startedCurrent &&
          cardRunCoversDive(ended, onDeviceOnly: _onDeviceOnly);
      if (dive.only == MediaType.video && !_startedCurrent) {
        if (cardCovered || _cancelled) {
          // The card's run looked at the photos again, which the batch
          // counted already: the dive is done, its result on the card.
          ended = null;
        } else {
          // The card's run stopped early or left videos out: the batch's
          // own video step still runs.
          _startedCurrent = true;
          await runs.start(
            dive.diveId,
            fresh: _fresh,
            onDeviceOnly: _onDeviceOnly,
            discardDownloads: _discardDownloads,
            operationId: _operationForApply,
            only: dive.only,
          );
          if (_disposed) return;
          ended = runs.stateOf(dive.diveId);
        }
      }
      if (_startedCurrent) runs.forget(dive.diveId);
      // Only its videos are left, for the second pass; a card's run that
      // looked at all of them makes that pass needless.
      if (left > 0 && cardCovered) _doneByCard.add(dive.diveId);
      _startedCurrent = false;
      final s = state!;
      final total = ended?.total ?? 0;
      _set(
        s.copyWith(
          // A dive counts once its last step is done.
          divesDone: s.divesDone + (left == 0 ? 1 : 0),
          // What the dive left out no longer counts towards the end.
          itemsPlanned: s.itemsPlanned - dive.items + total,
          itemsDone: s.itemsDone + (ended?.done ?? 0),
          currentDiveId: () => null,
          currentPlanned: 0,
          summary: ended == null
              ? s.summary
              : addSummaries(s.summary, ended.summary),
        ),
      );
    }
    if (_generation() != generation) stopped = true;
    if (_disposed) return;
    await _keep();
    if (_disposed) return;
    _clearPending();
    _set(
      state!.copyWith(
        phase: _cancelled || stopped
            ? SpeciesBatchPhase.cancelled
            : SpeciesBatchPhase.finished,
        currentDiveId: () => null,
      ),
    );
  }

  /// Hands [dives] to [_remember]; a write that fails costs only the
  /// resume, never the batch.
  Future<void> _keep({int? done}) async {
    final remember = _remember;
    if (remember == null) return;
    try {
      await remember(
        done == null
            ? null
            : (
                dives: _planned,
                done: done,
                onDeviceOnly: _onDeviceOnly,
                fresh: _fresh,
                discardDownloads: _discardDownloads,
              ),
      );
    } on Object catch (e) {
      _log.debug('Could not keep the batch for a restart', error: e);
    }
  }

  void _set(SpeciesBatchRunState s) {
    if (!_disposed) state = s;
  }
}
