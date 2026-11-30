import 'package:submersion/core/services/logger_service.dart';

/// Decides when the one-time catch-up of what the diver saw of catalogue
/// records may run (issue #5218), for the gear and the site catalogues.
///
/// It runs once a catalogue [C] is read. When sync is set up it also waits
/// for a sync pull to complete in this session: the answers column syncs as
/// one value, so a write made from answers read before the pull could
/// overwrite an answer the diver gave on another device. It runs again for
/// each catalogue read after that and after each later completed pull, so
/// links that arrive by sync are seeded too. Runs go one after another, and
/// a run that fails is logged and does not stop the next.
class CatalogueSeenCatchUpGate<C> {
  CatalogueSeenCatchUpGate(this._run);

  final Future<int> Function(C catalogue) _run;
  static final _log = LoggerService.forClass(CatalogueSeenCatchUpGate);

  bool _syncEnabled = false;
  bool _pulled = false;
  C? _catalogue;
  Future<void> _queue = Future.value();

  /// Settles once every run started so far has finished.
  Future<void> get idle => _queue;

  /// Whether sync is set up on this device. Turning it off forgets the
  /// pulls seen so far: once it is on again, possibly with another account,
  /// only a pull of that sync lets the catch-up run.
  void syncEnabled(bool enabled) {
    if (enabled == _syncEnabled) return;
    _syncEnabled = enabled;
    if (!enabled) _pulled = false;
    _maybeRun();
  }

  /// A sync pull has completed.
  void pullCompleted() {
    _pulled = true;
    _maybeRun();
  }

  /// A catalogue was read (bundled, cached or downloaded).
  void catalogueRead(C catalogue) {
    _catalogue = catalogue;
    _maybeRun();
  }

  void _maybeRun() {
    final catalogue = _catalogue;
    if (catalogue == null || (_syncEnabled && !_pulled)) return;
    _queue = _queue.then((_) async {
      try {
        await _run(catalogue);
      } catch (error, stackTrace) {
        _log.warning(
          'Could not record current catalogue values for existing links',
          error: error,
          stackTrace: stackTrace,
        );
      }
    });
  }
}
