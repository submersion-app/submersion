/// Converts [items] in order with [convert], letting waiting events run each
/// time [slice] has gone by.
///
/// For work that has to stay on this isolate, or that has nowhere else to go
/// because the app runs in a browser: a page that computes without a pause
/// draws nothing, not even its progress indicator, until it is done.
Future<List<R>> mapInSlices<T, R>(
  Iterable<T> items,
  R Function(T item) convert, {
  Duration slice = const Duration(milliseconds: 50),
}) async {
  final results = <R>[];
  final sinceBreak = Stopwatch()..start();
  for (final item in items) {
    results.add(convert(item));
    if (sinceBreak.elapsed >= slice) {
      // A timer, not a microtask: microtasks run before any event does.
      await Future<void>.delayed(Duration.zero);
      sinceBreak.reset();
    }
  }
  return results;
}
