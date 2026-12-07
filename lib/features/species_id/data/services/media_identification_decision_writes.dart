part of 'media_identification_service.dart';

/// Runs the read-then-write decision changes of one media item one after
/// another (issue #5165). Each reads the rows and writes what it decided
/// from them, so two at once could let the slower write a decision made
/// from rows the faster had already changed: a reconcile that read a row
/// before the diver dismissed it would accept it again.
class _DecisionWrites {
  final _tails = <String, Future<void>>{};

  /// Runs [change] once every change of [mediaId] queued before it is
  /// over. [change] must not throw: a failure is its own to log.
  Future<void> run(String mediaId, Future<void> Function() change) {
    final next = (_tails[mediaId] ?? Future<void>.value()).then(
      (_) => change(),
    );
    _tails[mediaId] = next;
    return next.whenComplete(() {
      if (identical(_tails[mediaId], next)) _tails.remove(mediaId);
    });
  }
}
