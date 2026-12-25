import 'package:flutter/material.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

/// Whether a whole-record operation (delete, re-parse, mark as logged and
/// the like) may run now on a page that offers editing (issue #4527).
///
/// Such an operation acts on the record at once and is its own History
/// entry, so it needs the record unlocked and a sitting with nothing to
/// save: what it writes must not be mixed up with the diver's held changes.
enum RecordOperationBlock {
  /// Unlocked with nothing to save: it may run.
  none,

  /// The page is locked.
  locked,

  /// The sitting has unsaved changes, or is being saved, or another
  /// operation is running.
  unsaved,

  /// This browser may only view the logbook (issue #4165): it never runs.
  viewOnly,
}

/// Runs a whole-record operation through a page's sitting
/// ([RecordEditController.runOperation]): what a card hands the controls on
/// it that act on the whole record.
typedef RecordOperationRunner =
    Future<void> Function(Future<bool> Function() operation);

/// The block for [controller], or null when the page offers no editing, so
/// its operations act as they always have, except in a view-only browser.
RecordOperationBlock? recordOperationBlockOf(
  RecordEditController<Object?>? controller,
) {
  if (!offersLogbookChanges) return RecordOperationBlock.viewOnly;
  if (controller == null) return null;
  if (!controller.isUnlocked) return RecordOperationBlock.locked;
  // A record being created is not stored yet: there is nothing for an
  // operation to act on until it is saved (issue #4527, plan 8).
  if (controller.isDirty || controller.isBusy || controller.isCreating) {
    return RecordOperationBlock.unsaved;
  }
  return RecordOperationBlock.none;
}

final _log = LoggerService.forClass(RecordEditController);

/// The runner for a page's whole-record operations, from its menus and from
/// the controls on its cards (Assign, the cylinder menu, a check-in). It
/// runs through [controller] and
/// logs a failure rather than throwing: every caller drops the Future, so a
/// failed write, or a failed read of the record after one, would otherwise
/// escape as an uncaught error. The operation's own message has told the
/// diver, and the page carries on as the controller left it (locked, after
/// a failed read). [record] names the record in the log.
RecordOperationRunner recordOperationRunnerOf(
  RecordEditController<Object?> controller, {
  String record = 'a record',
}) {
  return (operation) async {
    try {
      await controller.runOperation(operation);
    } catch (error, stackTrace) {
      _log.error(
        'A whole-record operation on $record failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  };
}

/// Why an operation is unavailable, or null when it is available. [plural]
/// is the caption over a menu's group of operations; a single control
/// gives its reason in the singular.
String? recordOperationReason(
  AppLocalizations l10n,
  RecordOperationBlock? block, {
  bool plural = false,
}) => switch (block) {
  null || RecordOperationBlock.none => null,
  RecordOperationBlock.locked =>
    plural ? l10n.recordEdit_unlockToUseThese : l10n.recordEdit_unlockToUseThis,
  RecordOperationBlock.unsaved => l10n.recordEdit_saveOrCancelFirst,
  RecordOperationBlock.viewOnly => l10n.viewOnly_title,
};

/// The caption line over a menu's operations while they are unavailable.
/// It cannot be chosen.
PopupMenuItem<T> recordOperationCaption<T>(
  BuildContext context,
  String reason,
) => PopupMenuItem<T>(
  key: const ValueKey('recordOperationCaption'),
  enabled: false,
  child: Text(reason, style: Theme.of(context).textTheme.bodySmall),
);

/// Whether [controller]'s whole-record operations may run now: always on a
/// page that offers no editing ([controller] null), never in a view-only
/// browser.
bool recordOperationsAvailable(RecordEditController<Object?>? controller) {
  final block = recordOperationBlockOf(controller);
  return block == null || block == RecordOperationBlock.none;
}

/// The caption over a record page menu's operations, to spread into the
/// menu: one line saying why they are unavailable, or nothing while they can
/// run or the page offers no editing.
List<PopupMenuEntry<T>> recordOperationMenuCaption<T>(
  BuildContext context,
  RecordEditController<Object?>? controller,
) {
  final reason = recordOperationReason(
    AppLocalizations.of(context),
    recordOperationBlockOf(controller),
    plural: true,
  );
  return [if (reason != null) recordOperationCaption<T>(context, reason)];
}

/// A button for a whole-record operation, drawn disabled with [reason] as
/// its tooltip while the operation is unavailable. It keeps its place and
/// size either way, so a page does not move when it is unlocked. A view-only
/// browser, where nothing unlocks, does not draw it.
class RecordOperationButton extends StatelessWidget {
  const RecordOperationButton({
    super.key,
    required this.reason,
    required this.builder,
    required this.onPressed,
  });

  /// Why the operation is unavailable, or null when it is available.
  final String? reason;

  /// Builds the button, handed null as its press while unavailable.
  final Widget Function(VoidCallback? onPressed) builder;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (!offersLogbookChanges) return const SizedBox.shrink();
    final reason = this.reason;
    if (reason == null) return builder(onPressed);
    return Tooltip(message: reason, child: builder(null));
  }
}
