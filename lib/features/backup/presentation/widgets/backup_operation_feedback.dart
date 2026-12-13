import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// The finished operation the Backups page last reported, so a result is
/// told once: not again when the desktop schedule's backup puts that same
/// state back after its run, and not again each time the page opens. Results
/// are matched by identity, so every result state must be a new object: a
/// const result would be the same instance on every run and told only once.
final backupOperationReportedProvider = StateProvider<BackupOperationState?>(
  (ref) => null,
);

/// The history backup whose own operation (share, save a copy, delete) is
/// running, by record id, so only its row spins. Null when none is.
final backupRecordInProgressProvider = StateProvider<String?>((ref) => null);

/// Runs [work] for the history backup [recordId], marking its row busy in
/// [busy] (`backupRecordInProgressProvider.notifier`) for as long as it runs,
/// even when it throws. While another row holds the mark it is left alone.
/// Callers read [busy] before any await, since the
/// widget whose ref it came from may be gone by the time [work] starts.
Future<T> runForBackupRecord<T>(
  StateController<String?> busy,
  String recordId,
  Future<T> Function() work,
) async {
  // Only one operation runs at a time, so a second row's action while
  // another row's runs is turned away by the notifier; it must not take the
  // mark from the row still working, nor clear it when it returns.
  final claimed = busy.state == null;
  if (claimed) busy.state = recordId;
  try {
    return await work();
  } finally {
    if (claimed && busy.mounted && busy.state == recordId) busy.state = null;
  }
}

/// Reports how each backup operation ended (backed up, saved, deleted,
/// failed) in a snack bar, over the page rather than in it.
///
/// The Backups page used to show the running operation and its result as a
/// line at the top of its list, which appeared in one frame and pushed every
/// row down just as the diver tapped one (issue #5463). The row that started
/// the work shows a [BackupRowSpinner] instead, and nothing on the page moves.
/// A finished restore is not reported here: the whole app answers it. A
/// result that ended while the page was closed is reported when it opens.
class BackupOperationSnackBars extends ConsumerStatefulWidget {
  const BackupOperationSnackBars({super.key, required this.child});

  final Widget child;

  /// A result longer than this many characters gets a close button and
  /// longer on screen: the locally-kept backup's explanation runs to a
  /// couple of sentences.
  static const _longMessageLength = 80;

  static const _longMessageDuration = Duration(seconds: 10);

  /// The snack bar for [state], or null when it is no result to tell: still
  /// running, idle, a finished restore, the one [reported] already, or one
  /// of [quietMessages], whose own screen is the answer (a share sheet).
  /// A failure stays until the diver closes it, since its reason can be
  /// long.
  static SnackBar? snackBarFor(
    BackupOperationState state, {
    BackupOperationState? reported,
    Set<String> quietMessages = const {},
  }) {
    if (identical(state, reported)) return null;
    final message = state.message;
    if (message == null || quietMessages.contains(message)) return null;
    final long = message.length > _longMessageLength;
    return switch (state.status) {
      BackupOperationStatus.success when long => SnackBar(
        content: Text(message),
        showCloseIcon: true,
        duration: _longMessageDuration,
      ),
      BackupOperationStatus.success => SnackBar(content: Text(message)),
      BackupOperationStatus.error => SnackBar(
        content: Text(message),
        showCloseIcon: true,
        persist: true,
      ),
      _ => null,
    };
  }

  @override
  ConsumerState<BackupOperationSnackBars> createState() =>
      _BackupOperationSnackBarsState();
}

class _BackupOperationSnackBarsState
    extends ConsumerState<BackupOperationSnackBars> {
  @override
  void initState() {
    super.initState();
    // A result that ended while the page was closed: tell it now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _report(ref.read(backupOperationProvider));
    });
  }

  /// Tells [state] in a snack bar, once. [live] when the diver watched the
  /// operation run on this page, which alone earns a haptic (issue #5715).
  void _report(BackupOperationState state, {bool live = false}) {
    final reported = ref.read(backupOperationReportedProvider.notifier);
    final snackBar = BackupOperationSnackBars.snackBarFor(
      state,
      reported: reported.state,
      quietMessages: {context.l10n.backup_operation_shareReady},
    );
    // Before the snack bar check: a finished restore and a quiet result
    // tell themselves elsewhere, yet the diver still watched them end.
    if (live) {
      final haptics = AppHaptics.of(context);
      switch (state.status) {
        case BackupOperationStatus.success ||
            BackupOperationStatus.restoreComplete:
          haptics.success();
        case BackupOperationStatus.error:
          haptics.warning();
        case BackupOperationStatus.idle || BackupOperationStatus.inProgress:
          break;
      }
    }
    if (snackBar == null) return;
    reported.state = state;
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BackupOperationState>(backupOperationProvider, (previous, next) {
      if (previous?.status != BackupOperationStatus.inProgress) return;
      _report(next, live: true);
    });
    return widget.child;
  }
}

/// A [ListTile]'s trailing slot that spins while the work that row started
/// runs. The slot is held at one size whether or not it spins, so the title
/// never loses width and wraps (a long translation, a large text size) just
/// as the spinner appears: the row keeps its size either way.
class BackupRowSpinner extends StatelessWidget {
  const BackupRowSpinner({super.key, required this.running});

  final bool running;

  /// Matches the 20 px glyph of a small icon, well inside a one-line tile.
  static const _size = 20.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _size,
      height: _size,
      child: running ? const CircularProgressIndicator(strokeWidth: 2) : null,
    );
  }
}
