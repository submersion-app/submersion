import 'dart:async';

/// What makes the offline copies keeper look again (issue #5443): the
/// library changing, debounced so a sync applying many rows costs one pass,
/// and the network changing, at once.
class OfflineCopiesTriggers {
  OfflineCopiesTriggers({
    required Stream<void> libraryChanges,
    required Stream<Object?> networkChanges,
    required void Function() reconcile,
    Duration debounce = const Duration(seconds: 2),
  }) {
    _subscriptions = [
      libraryChanges.listen((_) {
        _timer?.cancel();
        _timer = Timer(debounce, reconcile);
      }),
      networkChanges.listen((_) => reconcile()),
    ];
  }

  late final List<StreamSubscription<Object?>> _subscriptions;
  Timer? _timer;

  void dispose() {
    _timer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }
}
