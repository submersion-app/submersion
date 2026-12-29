import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/selection_controller.dart';

/// Which container the selection bar is rendered into.
enum SelectionBarShell {
  /// The surface owns the window chrome, so the bar is a real [AppBar].
  appBar,

  /// The surface is a pane or an embedded section, so the bar is a plain
  /// container placed above the list.
  pane,
}

/// The contextual bar shown while a surface is in selection mode.
///
/// One content builder, two shells. The baseline controls -- select all,
/// deselect all, delete -- are injected here rather than declared per surface,
/// so no list can ship without them. Surfaces contribute only their extras.
///
/// Delete is deliberately the one baseline control that never renders inline.
/// It sits at the bottom of the overflow menu, below a divider, so destroying a
/// whole selection takes a deliberate open-then-choose rather than a single tap
/// next to the controls a user reaches for constantly. That is a safety
/// property of the shared bar, not a per-surface choice: every surface inherits
/// it.
///
/// The action set and its ordering are computed once in [_buildControls] and
/// are identical in both shells; only the split between inline icons and the
/// overflow menu depends on [maxInlineActions] and the width the bar is given.
/// That is what stops the pane variant from quietly offering fewer actions
/// than the full-width one.
///
/// [maxInlineActions] is an upper bound, not a promise: on a narrow screen
/// the extras that would not fit beside the close button, the title, the
/// baseline controls and the overflow button move into the overflow menu
/// (#5188). Without that, an [AppBar] lays actions that are too wide over its
/// leading button and title, and since they paint on top they also take the
/// taps meant for close.
///
/// Leaving selection mode after an action is the third property injected
/// here rather than left to each surface. Every control -- inline icon,
/// overflow entry and the baseline delete -- routes through
/// [_runAndMaybeExit], which ends the mode on [BulkActionOutcome.completed]
/// and leaves it alone otherwise, so a finished action always returns the
/// diver to the normal list (#1262) while a cancelled or failed one keeps the
/// selection they built.
///
/// While the rows are loading ([SelectionController.rowsSettled] is false),
/// nothing that acts on rows can run: select-all, every extra (including
/// [BulkAction.alwaysEnabled] ones) and delete are disabled, and each
/// dispatch re-checks at tap time because the flag flips a frame before the
/// bar repaints. Close and deselect-all stay live; they only discard the
/// diver's own checks.
class SelectionAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// Menu value for the baseline delete entry.
  ///
  /// Fenced so it cannot collide with a surface-supplied [BulkAction.id],
  /// which lets [_buildControls] keep a single dispatch point for the menu.
  static const String _deleteMenuValue = '__selection_delete__';

  final SelectionController controller;

  /// Ids the surface will accept actions on, already filtered to exclude
  /// non-selectable rows. Select-all uses exactly this list, unless
  /// [loadAllIds] is given.
  final List<String> selectableIds;

  /// For a paged surface: loads the rows not loaded yet and returns every id,
  /// which select-all checks instead of [selectableIds] (issue #5022); see
  /// [SelectionController.selectAllAfterLoading]. Null when [selectableIds]
  /// already holds every row.
  final Future<List<String>?> Function()? loadAllIds;

  /// Rows exist past the loaded ones, so every loaded row checked is not
  /// every row checked, and select-all stays enabled.
  final bool hasUnloadedRows;

  /// Surface-specific extras: merge, export, bulk edit, and so on.
  ///
  /// See [_offered] for the ones the bar shows.
  final List<BulkAction> actions;

  final SelectionBarShell shell;

  /// Invoked by the baseline delete entry in the overflow menu, reporting
  /// whether the diver went through with it.
  ///
  /// Null only for surfaces that have no true delete -- the dive media section
  /// unlinks media from a dive without destroying files, so a trash entry
  /// there would misdescribe what it does. When null the delete entry is
  /// omitted entirely rather than rendered disabled, so the menu never shows a
  /// dead row. Every surface that can delete must pass this.
  final FutureOr<BulkActionOutcome> Function()? onDelete;

  /// How many extras render as inline icons before the rest overflow, at
  /// most; a bar too narrow for them shows fewer (see [_inlineCountFor]).
  ///
  /// Counts extras only. Delete is never inline, so it never consumes a slot
  /// and lowering this can never push delete back into the bar.
  final int maxInlineActions;

  /// Width budgeted for each control in the bar: an [IconButton] or the
  /// overflow [PopupMenuButton] at the standard density. Compact density
  /// makes them narrower, so this errs towards overflowing early.
  static const double _controlWidth = kMinInteractiveDimension;

  /// Inline baseline controls besides the extras: select all and deselect
  /// all.
  static const int _baselineControlCount = 2;

  /// The text scale [AppBar] clamps its title to (its private
  /// `_kMaxTitleTextScaleFactor`), so a large system text size is measured
  /// the way the app bar shell draws it.
  static const double _appBarTitleMaxTextScale = 1.34;

  const SelectionAppBar({
    super.key,
    required this.controller,
    required this.selectableIds,
    required this.actions,
    required this.shell,
    required this.onDelete,
    this.maxInlineActions = 3,
    this.loadAllIds,
    this.hasUnloadedRows = false,
  });

  /// The extras to show: a view-only browser offers only the ones that change
  /// nothing (issue #4165).
  List<BulkAction> get _offered => offersLogbookChanges
      ? actions
      : [
          for (final action in actions)
            if (!action.changesData) action,
        ];

  /// Whether this surface offers a delete at all.
  bool get _hasDelete => onDelete != null && offersLogbookChanges;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          _buildBar(context, constraints.maxWidth),
    );
  }

  Widget _buildBar(BuildContext context, double width) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, controller.rowsSettled]),
      builder: (context, _) {
        final state = controller.value;
        final count = state.count;
        // One line, ellipsized, in both shells: a squeezed count shrinks
        // rather than wrapping. AppBar does this for its own title; the pane
        // shell's Row does not.
        final title = Text(
          context.l10n.common_selection_countSelected(count),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        );
        final leading = IconButton(
          key: const ValueKey('selection_exit'),
          icon: const Icon(Icons.close),
          tooltip: context.l10n.common_selection_exitTooltip,
          onPressed: controller.exit,
        );
        final trailing = _buildControls(
          context,
          count,
          state.checkedIds,
          settled: controller.rowsSettled.value,
          inlineCount: _inlineCountFor(context, width, count),
        );

        switch (shell) {
          case SelectionBarShell.appBar:
            return AppBar(leading: leading, title: title, actions: trailing);
          case SelectionBarShell.pane:
            return Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: SizedBox(
                height: kToolbarHeight,
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: _paneTitleGap),
                    Expanded(child: title),
                    ...trailing,
                  ],
                ),
              ),
            );
        }
      },
    );
  }

  /// How many extras fit inline in a bar [width] wide, capped at
  /// [maxInlineActions].
  ///
  /// The bar must hold the close button and its spacing, the title, the two
  /// baseline controls and, when anything overflows or delete exists, the
  /// overflow button. What room is left takes extras one control at a time.
  /// The rest of the extras go to the overflow menu, so none is ever lost.
  ///
  /// The title's room is the width of the count the selection can reach (every
  /// selectable row, or the current count if higher), not of the current one,
  /// so the split holds steady while the diver checks rows rather than
  /// shuffling an icon into the menu as the count gains a digit. A paged list
  /// with rows still unloaded can reach a total the bar is not told, so it
  /// reserves for [_unloadedCountBound] instead, which keeps Select all (which
  /// loads every row first) from moving an icon too. The title is
  /// a soft claim: when even zero extras leave it less room, it is the title
  /// that shrinks (ellipsized on one line), never a control.
  int _inlineCountFor(BuildContext context, double width, int count) {
    final requested = math.min(maxInlineActions, _offered.length);
    if (!width.isFinite || requested <= 0) return math.max(requested, 0);

    final chrome = switch (shell) {
      // Leading slot plus the toolbar's spacing either side of the title, and
      // the side insets: a primary AppBar wraps its toolbar in a SafeArea, so
      // on a landscape phone with a cutout the toolbar is narrower than the
      // bar.
      SelectionBarShell.appBar =>
        MediaQuery.paddingOf(context).horizontal +
            (AppBarTheme.of(context).leadingWidth ?? kToolbarHeight) +
            2 *
                (AppBarTheme.of(context).titleSpacing ??
                    NavigationToolbar.kMiddleSpacing),
      // The close button and the gap after it.
      SelectionBarShell.pane => _controlWidth + _paneTitleGap,
    };
    final room =
        width -
        chrome -
        _titleWidth(
          context,
          math.max(
            count,
            hasUnloadedRows ? _unloadedCountBound : selectableIds.length,
          ),
        ) -
        _baselineControlCount * _controlWidth;
    final slots = math.max(0, (room / _controlWidth).floor());

    final menuShownAnyway = _hasDelete || _offered.length > requested;
    if (requested + (menuShownAnyway ? 1 : 0) <= slots) return requested;
    // Something overflows, so the menu button takes one of the slots.
    return (slots - 1).clamp(0, requested);
  }

  /// The count a paged list's title is measured for while rows are still
  /// unloaded: five digits, past the largest logs the app serves (around
  /// 15,000 dives).
  static const int _unloadedCountBound = 99999;

  /// Gap between the close button and the title in the pane shell.
  static const double _paneTitleGap = Spacing.s8;

  /// Width the title text needs to show `count` selected rows, in the style
  /// and text scale the shell renders it in.
  double _titleWidth(BuildContext context, int count) {
    final theme = Theme.of(context);
    // Only the size matters here, so colour is left out. AppBar falls back to
    // titleLarge in both Material versions; the pane's Material sets
    // bodyMedium as the default text style for its children.
    final style = switch (shell) {
      SelectionBarShell.appBar =>
        AppBarTheme.of(context).titleTextStyle ?? theme.textTheme.titleLarge,
      SelectionBarShell.pane => theme.textTheme.bodyMedium,
    };
    final painter = TextPainter(
      text: TextSpan(
        text: context.l10n.common_selection_countSelected(count),
        style: style,
      ),
      textDirection: Directionality.of(context),
      textScaler: switch (shell) {
        SelectionBarShell.appBar => MediaQuery.textScalerOf(
          context,
        ).clamp(maxScaleFactor: _appBarTitleMaxTextScale),
        SelectionBarShell.pane => MediaQuery.textScalerOf(context),
      },
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Run [handler] and end selection mode if it reports it finished.
  ///
  /// The single place the mode ends after an action, for inline icons,
  /// overflow entries and the baseline delete alike. A handler is free to
  /// call `exit()` earlier for its own reasons -- the delete paths do, so the
  /// bar disappears the instant the diver confirms rather than lingering
  /// through a slow bulk delete -- and this stays a no-op when it does:
  /// [SelectionState] defines `==`, so re-assigning the inactive state
  /// notifies nobody.
  Future<void> _runAndMaybeExit(
    FutureOr<BulkActionOutcome> Function() handler, {
    bool exitsOnComplete = true,
  }) async {
    // A control painted while the rows were settled can still be tapped in
    // the frame before the bar repaints disabled.
    if (!controller.rowsSettled.value) return;
    final outcome = await handler();
    if (outcome == BulkActionOutcome.completed && exitsOnComplete) {
      controller.exit();
    }
  }

  /// Check every row, loading first the ones a paged surface has not.
  void _selectAll() {
    final load = loadAllIds;
    if (load == null) {
      controller.selectAll(selectableIds);
      return;
    }
    _start(controller.selectAllAfterLoading(load), 'select all');
  }

  Future<void> _invoke(BulkAction action) => _runAndMaybeExit(
    action.onInvoke,
    exitsOnComplete: action.exitsSelectionOnComplete,
  );

  /// Start a dispatch from a synchronous widget callback.
  ///
  /// Fire-and-forget by necessity -- onPressed and onSelected cannot await --
  /// but not unlistened. A handler that throws instead of reporting
  /// [BulkActionOutcome.failed] would otherwise send its error to the zone,
  /// where the running app logs it as a bare uncaught error and a test blames
  /// whichever case happens to be running when it surfaces. [logFailure]
  /// attaches the listener and names the action in the log.
  ///
  /// The contract still holds on that path: the throw aborts
  /// [_runAndMaybeExit] before it can exit, so a failed action leaves the
  /// selection standing exactly as a reported failure would.
  void _start(Future<void> dispatch, String actionId) =>
      logFailure(dispatch, SelectionAppBar, 'run the $actionId bulk action');

  /// Baseline controls plus extras, in a fixed order, identical in both
  /// shells.
  List<Widget> _buildControls(
    BuildContext context,
    int count,
    Set<String> checkedIds, {
    required bool settled,
    required int inlineCount,
  }) {
    // A surface that picked the sentinel as an action id would have its menu
    // entry silently invoke onDelete instead of its own handler -- the wrong
    // handler, and a destructive one. BulkAction.id is free-form, so make the
    // collision fail loudly in debug rather than shipping that.
    assert(
      actions.every((action) => action.id != _deleteMenuValue),
      'BulkAction.id "$_deleteMenuValue" is reserved for the baseline delete '
      'entry; rename the action.',
    );

    final allChecked =
        !hasUnloadedRows &&
        count >= selectableIds.length &&
        selectableIds.isNotEmpty;
    bool enabledFor(BulkAction action) =>
        settled && action.isEnabledForSelection(count, checkedIds);
    final inline = _offered.take(inlineCount).toList();
    final overflow = _offered.skip(inlineCount).toList();

    return [
      IconButton(
        key: const ValueKey('selection_select_all'),
        icon: const Icon(Icons.select_all),
        tooltip: context.l10n.common_selection_selectAllTooltip,
        onPressed: allChecked || !settled ? null : _selectAll,
      ),
      IconButton(
        key: const ValueKey('selection_deselect_all'),
        icon: const Icon(Icons.deselect),
        tooltip: context.l10n.common_selection_deselectAllTooltip,
        onPressed: count == 0 ? null : controller.deselectAll,
      ),
      for (final action in inline)
        IconButton(
          key: ValueKey('selection_action_${action.id}'),
          icon: Icon(action.icon),
          tooltip: action.label,
          color: action.isDestructive
              ? Theme.of(context).colorScheme.error
              : null,
          onPressed: enabledFor(action)
              ? () => _start(_invoke(action), action.id)
              : null,
        ),
      if (overflow.isNotEmpty || _hasDelete)
        PopupMenuButton<String>(
          key: const ValueKey('selection_overflow'),
          itemBuilder: (context) => [
            for (final action in overflow)
              PopupMenuItem<String>(
                key: ValueKey('selection_menu_${action.id}'),
                value: action.id,
                enabled: enabledFor(action),
                child: ListTile(
                  leading: Icon(action.icon),
                  title: Text(action.label),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            if (_hasDelete) ...[
              // Delete sorts last, behind a divider, so it is never adjacent
              // to a benign entry the user is aiming for.
              if (overflow.isNotEmpty) const PopupMenuDivider(),
              _buildDeleteItem(context, count, settled: settled),
            ],
          ],
          // onSelected is synchronous, so the dispatch is deliberately
          // fire-and-forget: the menu closes now and the bar reacts when the
          // action reports back.
          onSelected: (id) {
            if (id == _deleteMenuValue) {
              _start(_invokeDelete(), 'delete');
              return;
            }
            for (final action in overflow) {
              if (action.id == id) {
                _start(_invoke(action), action.id);
                return;
              }
            }
          },
        ),
    ];
  }

  /// Run the baseline delete under the same exit rule as any other action.
  ///
  /// Destroying the checked rows always ends the mode, so there is no opt-out
  /// to carry here; the decision itself still lives in [_runAndMaybeExit].
  Future<void> _invokeDelete() async {
    final handler = onDelete;
    if (handler == null) return;
    await _runAndMaybeExit(handler);
  }

  /// The baseline delete entry.
  ///
  /// The colour is resolved here rather than left to the menu because the
  /// [ListTile] child resolves its own icon colour: an unconditional error
  /// colour would keep the row looking live while [PopupMenuItem.enabled] had
  /// already made it inert.
  PopupMenuItem<String> _buildDeleteItem(
    BuildContext context,
    int count, {
    required bool settled,
  }) {
    final theme = Theme.of(context);
    final enabled = settled && count > 0;
    final color = enabled ? theme.colorScheme.error : theme.disabledColor;

    return PopupMenuItem<String>(
      key: const ValueKey('selection_delete'),
      value: _deleteMenuValue,
      enabled: enabled,
      child: ListTile(
        leading: Icon(Icons.delete_outline, color: color),
        title: Text(
          MaterialLocalizations.of(context).deleteButtonTooltip,
          style: TextStyle(color: color),
        ),
        contentPadding: EdgeInsets.zero,
      ),
    );
  }
}
