import 'dart:async';

/// What is known about one repository and branch's history resets: when the
/// history was last reset, whether the host refused the last reset, and
/// whether deleted data waits in the history for a reset this device cannot
/// make (a browser on GitLab or Gitea).
typedef GitResetStatus = ({
  DateTime? lastResetAt,
  bool refused,
  bool removalPending,
});

/// History reset outcomes by repository and branch (the Git natural key),
/// with a stream of the keys whose outcome changed, so the Cloud sync page
/// can follow resets that happen while it is open.
class GitResetRecords {
  /// Nothing known: no reset seen, refused or waited for.
  static const GitResetStatus none = (
    lastResetAt: null,
    refused: false,
    removalPending: false,
  );

  final Map<String, DateTime> _lastResetAt = {};
  final Set<String> _refused = {};
  final Set<String> _pending = {};
  final StreamController<String> _changes = StreamController.broadcast();

  /// The keys whose status changed, one event per change.
  Stream<String> get changes => _changes.stream;

  GitResetStatus statusFor(String key) => (
    lastResetAt: _lastResetAt[key],
    refused: _refused.contains(key),
    removalPending: _pending.contains(key),
  );

  /// Records that [key]'s history was last reset [at].
  void noteReset(String key, DateTime at) {
    if (_lastResetAt[key] == at) return;
    _lastResetAt[key] = at;
    _announce(key);
  }

  /// Records whether the host refused [key]'s last history reset.
  void noteRefused(String key, {required bool refused}) =>
      _note(_refused, key, refused);

  /// Records whether [key]'s history waits for another device to reset it.
  void notePending(String key, {required bool pending}) =>
      _note(_pending, key, pending);

  void _note(Set<String> keys, String key, bool present) {
    if (present ? keys.add(key) : keys.remove(key)) _announce(key);
  }

  // Still recorded once disposed; there is just no one left to tell.
  void _announce(String key) {
    if (!_changes.isClosed) _changes.add(key);
  }

  void dispose() => _changes.close();
}
