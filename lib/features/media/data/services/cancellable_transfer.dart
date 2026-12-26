import 'dart:async';

/// Thrown into a transfer that was cancelled.
class TransferCancelled implements Exception {
  const TransferCancelled();

  @override
  String toString() => 'TransferCancelled';
}

/// One download under way: how far it has got, and a way to end it at once.
///
/// A download is written with `addStream`, which waits for the server's next
/// bytes. [follow] and [race] end that wait when [cancel] is called, so a
/// server that stopped sending cannot hold a cancelled download open.
class CancellableTransfer {
  CancellableTransfer({this.onProgress});

  /// Called when [progress] reaches another whole percent.
  final void Function()? onProgress;

  final _cancelled = Completer<void>();

  /// 0 to 1, or null before the server said how long the file is.
  double? progress;

  bool get cancelled => _cancelled.isCompleted;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  /// [work]'s answer, or [TransferCancelled] as soon as this is cancelled.
  /// What [work] comes to after that is dropped.
  Future<T> race<T>(Future<T> work) {
    final result = Completer<T>();
    work.then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object e, StackTrace st) {
        if (!result.isCompleted) result.completeError(e, st);
      },
    );
    unawaited(
      _cancelled.future.then((_) {
        if (!result.isCompleted) {
          result.completeError(const TransferCancelled());
        }
      }),
    );
    return result.future;
  }

  /// [body] with its bytes counted against [length], ending with
  /// [TransferCancelled] as soon as this is cancelled.
  Stream<List<int>> follow(Stream<List<int>> body, {int? length}) {
    late final StreamController<List<int>> out;
    late final StreamSubscription<List<int>> source;
    final known = length != null && length > 0;
    var received = 0;
    var told = -1;

    void tell() {
      if (!known) return;
      final fraction = (received / length).clamp(0.0, 1.0);
      final percent = (fraction * 100).floor();
      if (percent == told) return;
      told = percent;
      progress = fraction;
      onProgress?.call();
    }

    out = StreamController<List<int>>(
      onListen: () {
        tell();
        source = body.listen(
          (piece) {
            received += piece.length;
            tell();
            out.add(piece);
          },
          onError: out.addError,
          onDone: out.close,
        );
        unawaited(
          _cancelled.future.then((_) {
            if (out.isClosed) return;
            out.addError(const TransferCancelled());
            unawaited(source.cancel());
            unawaited(out.close());
          }),
        );
      },
      onPause: () => source.pause(),
      onResume: () => source.resume(),
      onCancel: () => source.cancel(),
    );
    return out.stream;
  }
}
