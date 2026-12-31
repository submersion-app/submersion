/// Native variant: a zero-length timer, which nothing slows down.
Future<void> eventLoopTurn() => Future<void>.delayed(Duration.zero);
