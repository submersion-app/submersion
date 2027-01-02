import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Logs the failed pushes of one operation with their size and how long they
/// ran, which tell a proxy's limit or timeout from a lost network.
///
/// A stale tip is held back rather than logged: usually a peer pushed first
/// and the change is simply rebuilt. Only the caller learns when it is the
/// end of the matter, and then calls [staleTipStands].
class GitPushLog {
  GitPushLog(this._log, this._host);

  final LoggerService _log;
  final String _host;
  void Function()? _heldBack;

  /// Runs [push], which sends [bytes], and passes its error on.
  Future<void> watch(int bytes, Future<void> Function() push) async {
    _heldBack = null;
    final watch = Stopwatch()..start();
    try {
      await push();
    } on Object catch (e) {
      final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      void write() => _log.warning(
        'Push of $bytes bytes to https://$_host failed after $seconds s',
        error: e,
      );
      if (e is GitException && e.code == GitErrorCode.staleTip) {
        _heldBack = write;
      } else {
        write();
      }
      rethrow;
    }
  }

  /// Logs the last push's stale tip: nothing will be rebuilt on a new one.
  void staleTipStands() {
    _heldBack?.call();
    _heldBack = null;
  }
}
