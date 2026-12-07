import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';

/// Reports how each backup operation ended (backed up, saved, shared,
/// deleted, failed) in a snack bar, over the page rather than in it.
///
/// The Backups page used to show the running operation and its result as a
/// line at the top of its list, which appeared in one frame and pushed every
/// row down just as the diver tapped one (issue #5463). The row that started
/// the work shows a [BackupRowSpinner] instead, and nothing on the page moves.
/// A finished restore is not reported here: the whole app answers it.
class BackupOperationSnackBars extends ConsumerWidget {
  const BackupOperationSnackBars({super.key, required this.child});

  final Widget child;

  /// A failure stays until the diver closes it, since its reason can be
  /// long; a success goes on its own after the theme's usual time.
  static SnackBar? snackBarFor(
    BackupOperationState? previous,
    BackupOperationState next,
  ) {
    if (previous?.status != BackupOperationStatus.inProgress) return null;
    final message = next.message;
    if (message == null) return null;
    return switch (next.status) {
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
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<BackupOperationState>(backupOperationProvider, (previous, next) {
      final snackBar = snackBarFor(previous, next);
      if (snackBar == null) return;
      ScaffoldMessenger.of(context).showSnackBar(snackBar);
    });
    return child;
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
