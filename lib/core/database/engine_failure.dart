/// Reading a database failure for a diver (issue #5174).
///
/// drift wraps a failure as it travels: a transaction whose rollback also
/// failed becomes a [CouldNotRollBackException] whose text carries the whole
/// stack of the first failure. (An error from the browser's database worker
/// arrives in drift's remote wrapper, whose text is the worker error's own,
/// so reading the text sees through it.) Shown as is, that filled the set-up step with hundreds of lines of wasm
/// stack.
library;

import 'package:drift/drift.dart' show CouldNotRollBackException;

/// The longest summary [errorSummary] returns, before its ellipsis.
const int kErrorSummaryMaxLength = 200;

/// The failures inside [error], [error] first: through a failed rollback to
/// both what caused it and what the rollback threw.
Iterable<Object> _failureChain(Object error) sync* {
  yield error;
  if (error is CouldNotRollBackException) {
    yield* _failureChain(error.cause);
    yield* _failureChain(error.exception);
  }
}

/// True when [error] is, or wraps, a WebAssembly trap: the browser's SQLite
/// engine failed inside itself (out-of-bounds memory, a corrupted table)
/// and every later call in the page fails too until it reloads.
///
/// A trap is a JavaScript `RuntimeError`, the one error the WebAssembly
/// standard defines for it; it reads as `RuntimeError: ...` once it reaches
/// Dart. Nothing in Dart itself throws an error by that name.
bool isWasmEngineTrap(Object error) => _failureChain(
  error,
).any((failure) => '$failure'.trimLeft().startsWith('RuntimeError:'));

/// [error] in one line a diver can read: the failure that started it (not
/// the rollback that failed after it), its first line only, at most [kErrorSummaryMaxLength] characters. The full error and its
/// stack still belong in the log.
String errorSummary(Object error) {
  if (error is CouldNotRollBackException) return errorSummary(error.cause);
  final line = '$error'
      .split('\n')
      .map((line) => line.trim())
      .firstWhere((line) => line.isNotEmpty, orElse: () => '');
  if (line.isEmpty) return '${error.runtimeType}';
  if (line.length <= kErrorSummaryMaxLength) return line;
  return '${line.substring(0, kErrorSummaryMaxLength)}…';
}
