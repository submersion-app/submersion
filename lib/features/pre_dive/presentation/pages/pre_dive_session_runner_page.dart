import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/entities/overdue_service_entry.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/domain/services/checklist_session_engine.dart';
import 'package:submersion/features/pre_dive/presentation/helpers/lapsing_screen_hold.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_hide_done_provider.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/out_of_range_dialog.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/recheck_dialog.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/session_item_tile.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/session_progress_row.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/session_section_header.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/step_note_dialog.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/value_entry_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Runs (or, once locked, displays) a pre-dive checklist session. Every tap
/// writes through to the database immediately: crash-safe resume for free,
/// and per-item completedAt stamped at tap time is honest audit evidence.
///
/// A strict-order run that sat for longer than the diver's pause asks whether
/// the last ticked step was really done before it goes on (issue #6075). The
/// answers live in the steps' stored times, not here, so they hold across a
/// restart and on the diver's other devices.
class PreDiveSessionRunnerPage extends ConsumerStatefulWidget {
  final String sessionId;

  const PreDiveSessionRunnerPage({super.key, required this.sessionId});

  @override
  ConsumerState<PreDiveSessionRunnerPage> createState() =>
      _PreDiveSessionRunnerPageState();
}

/// What the pause re-check found when the diver was about to act.
enum _Recheck {
  /// Nothing to ask.
  notDue,

  /// Asked just now, and the last step was done.
  confirmed,

  /// Asked and not confirmed, or a dialog is already open: do not act.
  held,
}

class _PreDiveSessionRunnerPageState
    extends ConsumerState<PreDiveSessionRunnerPage> {
  late final AppLifecycleListener _lifecycle;

  /// Outlives the page, unlike `ref`. A tick is judged against the store
  /// before it is written, and a diver who leaves meanwhile must not lose it.
  late final ProviderContainer _container;

  /// Any dialog this page opened. Coming back to the app does not stack a
  /// re-check on top of one; the write behind that dialog asks instead.
  bool _dialogOpen = false;
  bool _askedOnOpen = false;

  /// The step to bring into view once its reset reaches the list.
  String? _scrollToStep;
  final _stepKeys = <String, GlobalKey>{};

  /// When the diver last took back the step a re-check would ask about. That
  /// answers it as a "No" does, but a plain reset stores no time. Lost when
  /// the page closes, which only makes the run ask once more.
  DateTime? _settledAt;

  /// A strict-order run in progress keeps the screen on, within a bound.
  final _screenHold = LapsingScreenHold();
  bool _holdsScreen = false;

  String get sessionId => widget.sessionId;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _screenHold.release();
    super.dispose();
  }

  void _onResume() {
    if (_isOnTop) _recheck();
  }

  /// Whether nothing covers this page. The app shows it in a shell, so a
  /// dialog opens on the navigator above and leaves this page's own route
  /// current; each navigator up to the root is asked in turn.
  bool get _isOnTop {
    BuildContext? level = context;
    while (level != null) {
      final route = ModalRoute.of(level);
      if (route == null) return true;
      if (!route.isCurrent) return false;
      level = route.navigator?.context;
    }
    return true;
  }

  /// Restarts the screen hold after something the diver did. Its bound is the
  /// pause that makes a re-check due, or the default when that is off, so the
  /// screen sleeps at about the moment the run would have to ask.
  void _touchScreenHold() {
    if (!mounted || !_holdsScreen) return;
    _screenHold.touch(
      ref.read(checklistRecheckPauseProvider).duration ??
          ChecklistRecheckPause.defaultValue.duration!,
    );
  }

  /// Whether the page only shows [session]: it is finished, or this browser is
  /// view only (issue #4165) and the diver carries it on elsewhere.
  static bool _isReadOnly(PreDiveSession session) =>
      session.isLocked || !offersLogbookChanges;

  void _syncScreenHold(PreDiveSession session) {
    final wanted = session.strictOrder && !_isReadOnly(session);
    if (wanted == _holdsScreen) return;
    _holdsScreen = wanted;
    wanted ? _touchScreenHold() : _screenHold.release();
  }

  /// Opens a dialog, or returns null as if cancelled when the page is gone or
  /// a dialog is open already: taps can queue while the settings load, and two
  /// must not stack.
  Future<T?> _whileDialogOpen<T>(Future<T?> Function() open) async {
    if (_dialogOpen || !mounted) return null;
    _dialogOpen = true;
    try {
      return await open();
    } finally {
      _dialogOpen = false;
      _touchScreenHold();
    }
  }

  /// The run as the store holds it now, its steps in drawn order, or null when
  /// it is gone. A run can change on another device, and an answer takes a
  /// moment to reach the list; judged from the page, that would ask about the
  /// wrong step, ask twice, or finish a run that is not finished.
  Future<({PreDiveSession session, List<PreDiveSessionItem> steps})?>
  _storedRun() async {
    final repository = _container.read(preDiveSessionRepositoryProvider);
    final (session, items, sections) = await (
      repository.getSessionById(sessionId),
      repository.getItemsForSession(sessionId),
      repository.getSectionsForSession(sessionId),
    ).wait;
    if (session == null) return null;
    return (session: session, steps: _displayOrder(items, sections));
  }

  /// Asks about the last ticked step when a pause makes that due, and records
  /// the answer. With [acting], also holds the diver back from a step that is
  /// no longer theirs to take.
  Future<_Recheck> _recheck({PreDiveSessionItem? acting}) async {
    if (_dialogOpen) return _Recheck.held;
    final drawn = _container.read(preDiveSessionProvider(sessionId)).value;
    if (drawn == null) return _Recheck.held;
    if (_isReadOnly(drawn) || !drawn.strictOrder) return _Recheck.notDue;
    // Before the settings load the pause reads as the default, which would
    // ask a diver who chose Off. A failed load leaves the default standing.
    try {
      await _container.read(settingsProvider.notifier).settingsLoaded;
    } catch (_) {}
    var run = await _storedRun();
    if (_dialogOpen || run == null) return _Recheck.held;
    final due = ChecklistSessionEngine.isRecheckDue(
      session: run.session,
      items: run.steps,
      pause: _container.read(checklistRecheckPauseProvider).duration,
      now: clock.now(),
      settledAt: _settledAt,
    );
    if (due) {
      final step = ChecklistSessionEngine.recheckCandidate(run.steps)!;
      // Null too when the page has closed: nobody is there to ask, so nothing
      // that needs the answer may go on.
      final done = await _whileDialogOpen(() => _askAndRecord(step));
      if (done != true) return _Recheck.held;
      // The question can stand for hours. What the "Yes" confirmed, and what
      // comes next, are read again.
      run = await _storedRun();
      if (run == null) return _Recheck.held;
      final confirmed = run.steps.any(
        (i) => i.id == step.id && i.state == PreDiveItemState.done,
      );
      if (!confirmed) return _Recheck.held;
    }
    if (acting != null) {
      final current = run.steps.where((i) => i.id == acting.id).firstOrNull;
      if (current == null ||
          !ChecklistSessionEngine.isItemActionable(
            run.session,
            run.steps,
            current,
          )) {
        return _Recheck.held;
      }
    }
    return due ? _Recheck.confirmed : _Recheck.notDue;
  }

  /// The diver's answer about [step], once it is stored; null when there was
  /// none, or nowhere to store it. An answer is about the tick the question
  /// showed: when that was replaced meanwhile, it is dropped.
  Future<bool?> _askAndRecord(PreDiveSessionItem step) async {
    final done = await showRecheckDialog(context, step: step);
    if (done == null) return null;
    final repository = _container.read(preDiveSessionRepositoryProvider);
    try {
      final bool stored;
      if (done) {
        stored = await repository.recordReconfirmed(
          sessionId: sessionId,
          itemId: step.id,
          tickedAt: step.completedAt!,
        );
      } else {
        _scrollToStep = step.id;
        stored = await repository.recordRecheckFailed(
          sessionId: sessionId,
          itemId: step.id,
          tickedAt: step.completedAt!,
        );
      }
      if (stored) return done;
      _scrollToStep = null;
      return null;
    } on StateError {
      _scrollToStep = null;
      // The run was completed or aborted on another device while the dialog
      // was open. Its record is closed and the page is about to show that.
      final session = await repository.getSessionById(sessionId);
      if (session != null && !session.isLocked) rethrow;
      return null;
    }
  }

  /// Runs [action] unless a re-check is due. When one is, the diver answers it
  /// and then acts again. The action goes on even if the page has closed.
  Future<void> _act(
    Future<void> Function() action, {
    PreDiveSessionItem? on,
  }) async {
    _touchScreenHold();
    if (await _recheck(acting: on) == _Recheck.notDue) await action();
  }

  /// Whether a write may follow a dialog the diver may have walked away from.
  /// Here a "Yes" is enough to go on, so what they typed is not lost.
  Future<bool> _mayWrite({PreDiveSessionItem? on}) async =>
      await _recheck(acting: on) != _Recheck.held;

  /// Takes a step back to pending. Taking back the step a re-check would ask
  /// about settles the pause: the diver has just said it is not done, and the
  /// older step before it must not be asked about in its place.
  Future<void> _reset(
    List<PreDiveSessionItem> steps,
    PreDiveSessionItem item,
  ) async {
    if (ChecklistSessionEngine.recheckCandidate(steps)?.id == item.id) {
      _settledAt = clock.now();
    }
    await _setState(item, PreDiveItemState.pending);
  }

  /// Brings the step a "No" sent the diver back to into view, once the list
  /// shows it as pending.
  void _scrollToResetStep(List<PreDiveSessionItem> items) {
    final id = _scrollToStep;
    if (id == null) return;
    if (!items.any((i) => i.id == id && !i.isResolved)) return;
    _scrollToStep = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _stepKeys[id]?.currentContext;
      if (row == null || !row.mounted) return;
      Scrollable.ensureVisible(
        row,
        alignment: 0.3,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  /// Every step in the order the page draws them.
  static List<PreDiveSessionItem> _displayOrder(
    List<PreDiveSessionItem> items,
    List<PreDiveSessionSection> sections,
  ) => [
    for (final bucket in _groupBySection(items, sections).values) ...bucket,
  ];

  /// The steps under their sections, in the sections' own sort order (a frozen
  /// snapshot of the template's order at session start), unsectioned steps
  /// last. Strict order follows the rows as drawn, not raw sortOrder: the two
  /// differ once items are grouped, and a diver can only work the list in the
  /// order they see it.
  static Map<String?, List<PreDiveSessionItem>> _groupBySection(
    List<PreDiveSessionItem> items,
    List<PreDiveSessionSection> sections,
  ) {
    final grouped = <String?, List<PreDiveSessionItem>>{
      for (final s in sections) s.id: [],
    };
    final unsectioned = <PreDiveSessionItem>[];
    for (final item in items) {
      final bucket = item.sectionId == null ? null : grouped[item.sectionId];
      (bucket ?? unsectioned).add(item);
    }
    if (unsectioned.isNotEmpty) grouped[null] = unsectioned;
    return grouped;
  }

  Future<void> _setState(
    PreDiveSessionItem item,
    PreDiveItemState state, {
    double? valueNumber,
    String? note,
    List<OverdueServiceEntry>? overdueServices,
    bool freezeOverdueServices = false,
    double? sourceValueNumber,
    bool clearsReading = false,
  }) {
    return _container
        .read(preDiveSessionRepositoryProvider)
        .updateItemState(
          sessionId: sessionId,
          itemId: item.id,
          state: state,
          valueNumber: valueNumber,
          note: note,
          // Only a resolving call overwrites the snapshot, and it may
          // legitimately write null (an item with no linked equipment has
          // nothing to freeze). A plain `??` fallback could not express that,
          // so the intent is carried by the flag rather than by the value.
          // Every other call passes the item's existing snapshot straight
          // through: a transition to pending clears it repository-side
          // regardless, and a note or value edit that leaves the item
          // resolved must leave the snapshot untouched.
          overdueServices: freezeOverdueServices
              ? overdueServices
              : item.overdueServices,
          // Same rule as overdueServices: a call that supplies no fresh
          // reading (a note edit, say) must leave the frozen one alone.
          sourceValueNumber: sourceValueNumber ?? item.sourceValueNumber,
          clearsReading: clearsReading,
        );
  }

  /// Resolves [item] to [state], freezing its live service-clock list at
  /// this exact moment -- every configured clock, not only overdue ones,
  /// becomes a snapshot the instant the diver makes a decision, rather than
  /// staying tied to whatever the equipment's service clocks say later.
  Future<void> _resolve(
    PreDiveSessionItem item,
    PreDiveItemState state, {
    double? valueNumber,
    String? note,
    double? sourceValueNumber,
    bool clearsReading = false,
  }) async {
    final overdueServices = await _serviceEntriesFor(item);
    await _setState(
      item,
      state,
      valueNumber: valueNumber,
      note: note,
      overdueServices: overdueServices,
      freezeOverdueServices: true,
      sourceValueNumber: sourceValueNumber,
      clearsReading: clearsReading,
    );
  }

  /// The item's linked equipment's current service clocks, or null when the
  /// item has no linked equipment. Null and empty are deliberately
  /// different: null means there was nothing to check, while an empty list
  /// means the linked equipment was checked and has no configured clocks.
  /// Collapsing the two would store a snapshot for every unlinked item and
  /// lose that distinction.
  Future<List<OverdueServiceEntry>?> _serviceEntriesFor(
    PreDiveSessionItem item,
  ) async {
    final equipmentId = item.equipmentId;
    if (equipmentId == null) return null;
    // The same batched evaluation the rows display, so freezing a row never
    // brings back a provider per row.
    final clocks = await _container.read(
      sessionServiceClocksProvider(sessionId).future,
    );
    final statuses = clocks[equipmentId] ?? const [];
    return [
      for (final status in statuses) OverdueServiceEntry.fromStatus(status),
    ];
  }

  Future<void> _editValue(
    List<PreDiveSessionItem> items,
    PreDiveSessionItem item,
  ) async {
    // Read the source at the moment the dialog opens and freeze whatever it
    // said when the diver confirms. A linearity item that is unlinked, or
    // whose source is still unanswered, records its own reading regardless.
    final sourceValue = item.isCellLinearity
        ? _currentSourceValue(items, item)
        : null;
    ReadingEntry? entry;
    while (true) {
      final previous = entry;
      entry = await _whileDialogOpen(
        () => showDialog<ReadingEntry>(
          context: context,
          builder: (context) => ValueEntryDialog(
            item: item,
            sourceValue: sourceValue,
            initialText: previous?.text,
            initialNote: previous?.note,
          ),
        ),
      );
      if (entry == null) return;
      final probe = item.copyWith(
        valueNumber: entry.value,
        sourceValueNumber: sourceValue,
      );
      var state = PreDiveItemState.done;
      if (probe.valueOutOfRange) {
        // A reading outside its range is a decision, never a silent save.
        final keep = await _whileDialogOpen(
          () => showOutOfRangeDialog(context, probe: probe),
        );
        if (keep != true) {
          if (!mounted) return;
          continue;
        }
        state = PreDiveItemState.flagged;
      }
      if (!await _mayWrite(on: item)) return;
      await _resolve(
        item,
        state,
        valueNumber: entry.value,
        note: entry.note,
        sourceValueNumber: sourceValue,
        clearsReading: entry.value == null,
      );
      return;
    }
  }

  /// The current value of [item]'s source row, or null when it is unlinked,
  /// missing, or not yet answered.
  static double? _currentSourceValue(
    List<PreDiveSessionItem> items,
    PreDiveSessionItem item,
  ) {
    final sourceId = item.sourceItemId;
    if (sourceId == null) return null;
    for (final candidate in items) {
      if (candidate.id == sourceId) return candidate.valueNumber;
    }
    return null;
  }

  /// Whether the source item no longer holds the reading frozen onto [item]:
  /// it was taken again, or cleared, which an optional value allows (#6271).
  /// A source that is not there, or is as the run started, says nothing: its
  /// reading may not have synced yet.
  ///
  /// Only a resolved item can be stale: a pending one has frozen nothing
  /// yet, so there is no discrepancy to report.
  static bool _isSourceStale(
    List<PreDiveSessionItem> items,
    PreDiveSessionItem item,
  ) {
    if (!item.isCellLinearity) return false;
    final frozen = item.sourceValueNumber;
    if (frozen == null) return false;
    return items.any(
      (source) =>
          source.id == item.sourceItemId &&
          source.valueNumber != frozen &&
          !_isUntouched(source),
    );
  }

  /// Whether no answer has reached [item] since the run started. A step that
  /// was cleared and then undone is pending and empty too, but was written.
  static bool _isUntouched(PreDiveSessionItem item) =>
      !item.isResolved &&
      item.valueNumber == null &&
      !item.updatedAt.isAfter(item.createdAt);

  Future<void> _addNote(PreDiveSessionItem item) async {
    final note = await _whileDialogOpen(
      () => showDialog<String>(
        context: context,
        builder: (context) => StepNoteDialog(item: item),
      ),
    );
    if (note == null || !mounted) return;
    // Preserve the current state; only the note changes. _setState keeps
    // item.overdueServices untouched since no fresh snapshot is passed.
    await _setState(item, item.state, note: note);
  }

  Future<void> _flag(PreDiveSessionItem item) async {
    final note = await _whileDialogOpen(
      () => showDialog<String>(
        context: context,
        builder: (context) => StepNoteDialog(item: item),
      ),
    );
    // Flagging without a note is allowed; dialog cancel aborts.
    if (note == null || !await _mayWrite(on: item)) return;
    await _resolve(item, PreDiveItemState.flagged, note: note);
  }

  /// Completes the run if it is still ready to be: a required step may have
  /// been reset since the button was drawn, here by a "No" or elsewhere, and a
  /// completed run is locked for good.
  Future<void> _complete() async {
    var run = await _storedRun();
    if (run == null || !_isReady(run.session, run.steps)) return;
    final flagged = ChecklistSessionEngine.flaggedCount(run.steps);
    if (flagged > 0) {
      if (!mounted) return;
      final l10n = context.l10n;
      final confirmed = await _confirm(
        message: l10n.preDive_runner_completeFlagged(flagged),
        action: l10n.preDive_runner_complete,
      );
      if (!confirmed || !await _mayWrite()) return;
      run = await _storedRun();
      if (run == null || !_isReady(run.session, run.steps)) return;
    }
    await _container
        .read(preDiveSessionRepositoryProvider)
        .completeSession(sessionId);
  }

  static bool _isReady(
    PreDiveSession session,
    List<PreDiveSessionItem> steps,
  ) => !session.isLocked && ChecklistSessionEngine.canComplete(steps);

  Future<void> _abort() async {
    final l10n = context.l10n;
    final confirmed = await _confirm(
      title: l10n.preDive_runner_abort,
      message: l10n.preDive_runner_abortConfirm,
      action: l10n.preDive_runner_abort,
      actionColor: Theme.of(context).colorScheme.error,
    );
    if (!confirmed || !mounted) return;
    await ref.read(preDiveSessionRepositoryProvider).abortSession(sessionId);
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<bool> _confirm({
    String? title,
    required String message,
    required String action,
    Color? actionColor,
  }) async {
    final confirmed = await _whileDialogOpen(
      () => showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: title == null ? null : Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.l10n.common_action_cancel),
            ),
            FilledButton(
              style: actionColor == null
                  ? null
                  : FilledButton.styleFrom(backgroundColor: actionColor),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ),
    );
    return confirmed ?? false;
  }

  String _statusLabel(PreDiveSessionStatus status) {
    return switch (status) {
      PreDiveSessionStatus.inProgress =>
        context.l10n.preDive_sessions_statusInProgress,
      PreDiveSessionStatus.completed =>
        context.l10n.preDive_sessions_statusCompleted,
      PreDiveSessionStatus.aborted =>
        context.l10n.preDive_sessions_statusAborted,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final sessionAsync = ref.watch(preDiveSessionProvider(sessionId));
    final itemsAsync = ref.watch(preDiveSessionItemsProvider(sessionId));
    final sectionsAsync = ref.watch(preDiveSessionSectionsProvider(sessionId));
    final session = sessionAsync.value;
    final items = itemsAsync.value;
    final sessionSections = sectionsAsync.value;

    if (session == null || items == null || sessionSections == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child:
              sessionAsync.hasError ||
                  itemsAsync.hasError ||
                  sectionsAsync.hasError
              ? Text(
                  (sessionAsync.error ??
                          itemsAsync.error ??
                          sectionsAsync.error)
                      .toString(),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }

    final resolved = ChecklistSessionEngine.resolvedCount(items);
    final flagged = ChecklistSessionEngine.flaggedCount(items);
    final canComplete = ChecklistSessionEngine.canComplete(items);
    // A display filter only: strict order and the re-check read every step.
    // A locked run is a record, so it always shows all of them.
    final hideDone = !session.isLocked && ref.watch(preDiveHideDoneProvider);

    final grouped = _groupBySection(items, sessionSections);
    final sectionTitleById = {for (final s in sessionSections) s.id: s.title};
    final displayOrdered = [for (final bucket in grouped.values) ...bucket];

    if (!_askedOnOpen) {
      _askedOnOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recheck();
      });
    }
    _scrollToResetStep(items);
    _syncScreenHold(session);

    return Scaffold(
      appBar: AppBar(
        title: Text(session.templateName),
        actions: [
          if (flagged > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Chip(
                  avatar: Icon(
                    Icons.flag,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                  label: Text(l10n.preDive_runner_flaggedBadge(flagged)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          if (!_isReadOnly(session))
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: l10n.preDive_runner_abort,
              onPressed: () => _abort(),
            ),
        ],
      ),
      body: Column(
        children: [
          SessionProgressRow(
            resolved: resolved,
            total: items.length,
            hideDone: hideDone,
            onHideDoneChanged: session.isLocked
                ? null
                : ref.read(preDiveHideDoneProvider.notifier).set,
          ),
          if (session.isLocked)
            Container(
              width: double.infinity,
              color: theme.colorScheme.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                '${l10n.preDive_runner_locked} - '
                '${_statusLabel(session.status)}'
                // Time of day, not just the date: the gap between finishing
                // the checklist and splashing is what the run is evidence of,
                // and it is what auto-links this run to a dive. l10n is
                // threaded through so the date/time connector is translated
                // rather than falling back to a hardcoded English "at".
                '${session.completedAt == null ? '' : ' - ${ref.watch(unitFormatterProvider).formatDateTime(session.completedAt, l10n: l10n)}'}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          Expanded(
            // Every row is built, not only those on screen: "take me back" has
            // to scroll to a step that may be far above.
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in grouped.entries) ...[
                    if (entry.key != null && entry.value.isNotEmpty)
                      SessionSectionHeader(
                        title: sectionTitleById[entry.key]!,
                        resolved: ChecklistSessionEngine.resolvedCount(
                          entry.value,
                        ),
                        total: entry.value.length,
                      ),
                    for (final item in entry.value)
                      if (!hideDone || !item.isResolved)
                        SessionItemTile(
                          key: _stepKeys.putIfAbsent(item.id, GlobalKey.new),
                          session: session,
                          sortedItems: displayOrdered,
                          item: item,
                          onDone: () => _act(
                            () => _resolve(item, PreDiveItemState.done),
                            on: item,
                          ),
                          onSkip: () => _act(
                            () => _resolve(item, PreDiveItemState.skipped),
                            on: item,
                          ),
                          onFlag: () => _act(() => _flag(item), on: item),
                          onEditValue: () =>
                              _act(() => _editValue(items, item), on: item),
                          isSourceStale: _isSourceStale(items, item),
                          onAddNote: () => _addNote(item),
                          onReset: () => _reset(displayOrdered, item),
                        ),
                  ],
                  if (hideDone && items.isNotEmpty && resolved == items.length)
                    Padding(
                      padding: const EdgeInsets.all(Spacing.s16),
                      child: Text(
                        l10n.preDive_runner_allResolved,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  const SizedBox(height: 88),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _isReadOnly(session)
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: canComplete ? () => _act(_complete) : null,
                  child: Text(l10n.preDive_runner_complete),
                ),
              ),
            ),
    );
  }
}
