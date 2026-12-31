import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

/// Decides when the one-time catch-up of what the diver saw of catalogue
/// records may run (issue #5218), for the gear and the site catalogues.
///
/// It runs once a catalogue [C] is read and the sync the device is on is
/// known ([syncIdentity]). When sync is set up it also waits for a pull of
/// that sync to complete in this session: the answers column syncs as one
/// value, so a write made from answers read before the pull could overwrite
/// an answer the diver gave on another device. A pull counts only for the
/// sync it was made on: another account, or sync turned off and on again,
/// waits for a pull of its own. It runs again for each catalogue read after
/// that and after each later completed pull, so links that arrive by sync
/// are seeded too.
///
/// Runs go one after another, and requests made while one waits to start
/// join it. Each checks again when it starts, with the newest catalogue,
/// so one queued before the sync changed does not run. A run that fails is
/// logged and does not stop the next.
class CatalogueSeenCatchUpGate<C> {
  CatalogueSeenCatchUpGate(this._run);

  final Future<int> Function(C catalogue) _run;
  static final _log = LoggerService.forClass(CatalogueSeenCatchUpGate);

  /// Null while not known, empty with sync off, else the sync's identity.
  String? _identity;

  /// The sync a pull last completed on in this session.
  String? _pulledFor;
  C? _catalogue;
  Future<void> _queue = Future.value();

  /// A run is queued and has not started: a new request joins it.
  bool _waiting = false;

  /// Settles once every run started so far has finished.
  Future<void> get idle => _queue;

  /// The sync the device is on: null while it is not known yet (the last
  /// provider is still being restored at launch, or the account is being
  /// read), empty with sync off, else an identity of the provider and the
  /// account. Turning sync off forgets the pulls seen so far.
  void syncIdentity(String? identity) {
    if (identity == _identity) return;
    _identity = identity;
    if (identity == '') _pulledFor = null;
    _maybeRun();
  }

  /// A sync pull has completed on the sync [on] (its identity when it
  /// started). It counts only when that is the sync the device is on now:
  /// a sync of another account that finishes after a switch does not.
  void pullCompleted(String? on) {
    final identity = _identity;
    if (on != null && on.isNotEmpty && on == identity) _pulledFor = on;
    _maybeRun();
  }

  /// A catalogue was read (bundled, cached or downloaded).
  void catalogueRead(C catalogue) {
    _catalogue = catalogue;
    _maybeRun();
  }

  bool get _mayRun {
    // What the diver saw is part of the logbook (issue #4165).
    if (ViewOnlyMode.instance.isActive) return false;
    final identity = _identity;
    if (_catalogue == null || identity == null) return false;
    return identity.isEmpty || _pulledFor == identity;
  }

  void _maybeRun() {
    if (!_mayRun || _waiting) return;
    _waiting = true;
    _queue = _queue.then((_) async {
      _waiting = false;
      // Checked again when it starts: the sync may have changed since.
      final catalogue = _catalogue;
      if (!_mayRun || catalogue == null) return;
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
