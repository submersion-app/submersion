import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/overdue_service_entry.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/domain/services/cell_linearity.dart';
import 'package:submersion/features/pre_dive/domain/services/checklist_session_engine.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/recheck_dialog.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/session_item_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Runs (or, once locked, displays) a pre-dive checklist session. Every tap
/// writes through to the database immediately: crash-safe resume for free,
/// and per-item completedAt stamped at tap time is honest audit evidence.
///
/// A strict-order run that sat for longer than the diver's pause asks whether
/// the last ticked step was really done before it goes on (issue #6075). What
/// was asked and answered lives in the steps' stored times, not here, so it
/// holds across a restart and on the diver's other devices.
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

  /// Any dialog this page opened. Coming back to the app does not stack a
  /// re-check on top of one; the write behind that dialog asks instead.
  bool _dialogOpen = false;
  bool _askedOnOpen = false;

  /// The step to bring into view once its reset reaches the list.
  String? _scrollToStep;
  final _stepKeys = <String, GlobalKey>{};

  String get sessionId => widget.sessionId;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onResume() {
    if (ModalRoute.of(context)?.isCurrent ?? true) _recheck();
  }

  Future<T?> _whileDialogOpen<T>(Future<T?> Function() open) async {
    _dialogOpen = true;
    try {
      return await open();
    } finally {
      _dialogOpen = false;
    }
  }

  /// Asks about the last ticked step when a pause makes that due, and records
  /// the answer.
  Future<_Recheck> _recheck() async {
    if (_dialogOpen) return _Recheck.held;
    // Before the settings load the pause reads as the default, which would
    // ask a diver who chose Off. A failed load leaves the default standing.
    try {
      await ref.read(settingsProvider.notifier).settingsLoaded;
    } catch (_) {}
    if (!mounted || _dialogOpen) return _Recheck.held;
    final session = ref.read(preDiveSessionProvider(sessionId)).value;
    final items = ref.read(preDiveSessionItemsProvider(sessionId)).value;
    final sections = ref.read(preDiveSessionSectionsProvider(sessionId)).value;
    if (session == null || items == null || sections == null) {
      return _Recheck.held;
    }
    final ordered = [
      for (final bucket in _groupBySection(items, sections).values) ...bucket,
    ];
    final now = clock.now();
    final due = ChecklistSessionEngine.isRecheckDue(
      session: session,
      items: ordered,
      pause: ref.read(checklistRecheckPauseProvider).duration,
      now: now,
    );
    if (!due) return _Recheck.notDue;
    final step = ChecklistSessionEngine.recheckCandidate(ordered)!;
    final done = await _whileDialogOpen(
      () => showRecheckDialog(
        context,
        step: step,
        elapsed: now.difference(step.completedAt!),
      ),
    );
    if (!mounted || done == null) return _Recheck.held;
    final repository = ref.read(preDiveSessionRepositoryProvider);
    try {
      if (done) {
        await repository.reconfirmItem(sessionId: sessionId, itemId: step.id);
        return _Recheck.confirmed;
      }
      _scrollToStep = step.id;
      await repository.failRecheck(sessionId: sessionId, itemId: step.id);
    } on StateError {
      // The run was completed or aborted on another device while the dialog
      // was open. Its record is closed and the page is about to show that.
      _scrollToStep = null;
    }
    return _Recheck.held;
  }

  /// Runs [action] unless a re-check is due. When one is, the diver answers it
  /// and then acts again.
  Future<void> _act(Future<void> Function() action) async {
    if (await _recheck() == _Recheck.notDue && mounted) await action();
  }

  /// Whether a write may follow a dialog the diver may have walked away from.
  /// Here a "Yes" is enough to go on, so what they typed is not lost.
  Future<bool> _mayWrite() async =>
      await _recheck() != _Recheck.held && mounted;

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
  }) {
    return ref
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
    final clocks = await ref.read(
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
    final result = await _whileDialogOpen(
      () => showDialog<({double? value, String? note})>(
        context: context,
        builder: (context) =>
            _ValueEntryDialog(item: item, sourceValue: sourceValue),
      ),
    );
    if (result == null || !await _mayWrite()) return;
    await _resolve(
      item,
      PreDiveItemState.done,
      valueNumber: result.value,
      note: result.note,
      sourceValueNumber: sourceValue,
    );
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

  /// The source item's current value when it no longer matches the reading
  /// frozen onto [item], or null when there is nothing to flag.
  ///
  /// Only a resolved item can be stale: a pending one has frozen nothing
  /// yet, so there is no discrepancy to report.
  static double? _staleSourceValue(
    List<PreDiveSessionItem> items,
    PreDiveSessionItem item,
  ) {
    if (!item.isCellLinearity) return null;
    final frozen = item.sourceValueNumber;
    if (frozen == null) return null;
    final current = _currentSourceValue(items, item);
    if (current == null || current == frozen) return null;
    return current;
  }

  Future<void> _addNote(PreDiveSessionItem item) async {
    final note = await _whileDialogOpen(
      () => showDialog<String>(
        context: context,
        builder: (context) => _NoteDialog(item: item),
      ),
    );
    if (note == null) return;
    // Preserve the current state; only the note changes. _setState keeps
    // item.overdueServices untouched since no fresh snapshot is passed.
    await _setState(item, item.state, note: note);
  }

  Future<void> _flag(PreDiveSessionItem item) async {
    final note = await _whileDialogOpen(
      () => showDialog<String>(
        context: context,
        builder: (context) => _NoteDialog(item: item),
      ),
    );
    // Flagging without a note is allowed; dialog cancel aborts.
    if (note == null || !await _mayWrite()) return;
    await _resolve(item, PreDiveItemState.flagged, note: note);
  }

  Future<void> _complete(List<PreDiveSessionItem> items) async {
    final l10n = context.l10n;
    final flagged = ChecklistSessionEngine.flaggedCount(items);
    if (flagged > 0) {
      final confirmed = await _confirm(
        message: l10n.preDive_runner_completeFlagged(flagged),
        action: l10n.preDive_runner_complete,
      );
      if (!confirmed || !await _mayWrite()) return;
    }
    await ref.read(preDiveSessionRepositoryProvider).completeSession(sessionId);
  }

  Future<void> _abort() async {
    final l10n = context.l10n;
    final confirmed = await _confirm(
      title: l10n.preDive_runner_abort,
      message: l10n.preDive_runner_abortConfirm,
      action: l10n.preDive_runner_abort,
      actionColor: Theme.of(context).colorScheme.error,
    );
    if (!confirmed) return;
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
          if (!session.isLocked)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: l10n.preDive_runner_abort,
              onPressed: () => _abort(),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: items.isEmpty ? 0 : resolved / items.length,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  l10n.preDive_runner_progress(resolved, items.length),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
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
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: Text(
                          sectionTitleById[entry.key]!,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    for (final item in entry.value)
                      SessionItemTile(
                        key: _stepKeys.putIfAbsent(item.id, GlobalKey.new),
                        session: session,
                        sortedItems: displayOrdered,
                        item: item,
                        onDone: () =>
                            _act(() => _resolve(item, PreDiveItemState.done)),
                        onSkip: () => _act(
                          () => _resolve(item, PreDiveItemState.skipped),
                        ),
                        onFlag: () => _act(() => _flag(item)),
                        onEditValue: () => _act(() => _editValue(items, item)),
                        staleSourceValue: _staleSourceValue(items, item),
                        onAddNote: () => _addNote(item),
                        onReset: () =>
                            _setState(item, PreDiveItemState.pending),
                      ),
                  ],
                  const SizedBox(height: 88),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: session.isLocked
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: canComplete
                      ? () => _act(() => _complete(items))
                      : null,
                  child: Text(l10n.preDive_runner_complete),
                ),
              ),
            ),
    );
  }
}

/// Number entry for a `value` item or a `cellLinearity` one.
///
/// A linearity item additionally shows the cell's air reading above the
/// field and a live expected-mV and linearity readout below it, recomputed
/// on each keystroke so the diver sees the result before committing to it.
///
/// Owns its controllers and disposes them in its own [State.dispose] (see
/// the checklist item dialog for why).
class _ValueEntryDialog extends StatefulWidget {
  final PreDiveSessionItem item;

  /// The source item's air reading, for a cell linearity item. Null for a
  /// plain value item, and for a linearity item whose air reading has not
  /// been taken yet.
  final double? sourceValue;

  const _ValueEntryDialog({required this.item, this.sourceValue});

  @override
  State<_ValueEntryDialog> createState() => _ValueEntryDialogState();
}

class _ValueEntryDialogState extends State<_ValueEntryDialog> {
  late final TextEditingController _valueController;
  final _valueFormKey = GlobalKey<FormState>();
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    final value = widget.item.valueNumber;
    _valueController = TextEditingController(
      text: value == null ? '' : formatDecimalForInput(value),
    );
    _noteController = TextEditingController(text: widget.item.note);
  }

  @override
  void dispose() {
    _valueController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// The live readout, recomputed on every keystroke from the text in the
  /// field rather than from the stored value, so the diver sees the answer
  /// before committing to it. Null when there is nothing to compute.
  String? _readout(BuildContext context) {
    if (!widget.item.isCellLinearity) return null;
    final typed = switch (readNumber(_valueController.text)) {
      NumberValue(:final value) => value,
      // Nothing to compute yet; an unreadable value shows its own error.
      NumberBlank() || NumberInvalid() => null,
    };
    final expected = CellLinearity.expectedO2Millivolts(widget.sourceValue);
    final percent = CellLinearity.percent(
      airMillivolts: widget.sourceValue,
      o2Millivolts: typed,
    );
    if (expected == null || percent == null) return null;
    return context.l10n.preDive_runner_linearityReadout(
      formatFixedForDisplay(expected, 1),
      percent.round().toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isLinearity = widget.item.isCellLinearity;
    final readout = _readout(context);
    return AlertDialog(
      title: Text(widget.item.valueLabel ?? widget.item.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isLinearity)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                widget.sourceValue == null
                    ? '${l10n.preDive_runner_cellInAir}: '
                          '${l10n.preDive_runner_cellInAirMissing}'
                    : '${l10n.preDive_runner_cellInAir}: '
                              '${formatDecimalForDisplay(widget.sourceValue!)} '
                              '${widget.item.valueUnit ?? ''}'
                          .trim(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Form(
            key: _valueFormKey,
            child: TextFormField(
              controller: _valueController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: numberValidator(context),
              onChanged: isLinearity ? (_) => setState(() {}) : null,
              decoration: InputDecoration(
                labelText: isLinearity
                    ? l10n.preDive_runner_enterO2Value
                    : l10n.preDive_runner_enterValue,
                suffixText: widget.item.valueUnit,
              ),
            ),
          ),
          if (readout != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(readout, style: theme.textTheme.bodyMedium),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _noteController,
            decoration: InputDecoration(labelText: l10n.preDive_runner_addNote),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () {
            // An unreadable value used to record the item with no value.
            if (!_valueFormKey.currentState!.validate()) return;
            Navigator.of(context).pop((
              value: switch (readNumber(_valueController.text)) {
                NumberValue(:final value) => value,
                NumberBlank() => null, // no value recorded, as before
                NumberInvalid() => null, // unreachable: validated above
              },
              note: _noteController.text.trim(),
            ));
          },
          child: Text(l10n.common_action_ok),
        ),
      ],
    );
  }
}

/// Free-text note entry, used for Add note and for Flag.
class _NoteDialog extends StatefulWidget {
  final PreDiveSessionItem item;

  const _NoteDialog({required this.item});

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.item.note);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.item.title),
      content: TextField(
        controller: _noteController,
        autofocus: true,
        decoration: InputDecoration(labelText: l10n.preDive_runner_addNote),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_noteController.text.trim()),
          child: Text(l10n.common_action_ok),
        ),
      ],
    );
  }
}
