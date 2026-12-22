import 'package:drift/drift.dart' show CouldNotRollBackException;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/engine_failure.dart';

/// What a JavaScript error reads as once it reaches Dart: its name, a colon
/// and its message, the way drift passes a worker's error along.
class _JsError {
  const _JsError(this.text);

  final String text;

  @override
  String toString() => text;
}

const _safariTrap =
    "RuntimeError: Out of bounds memory access (evaluating 'this.d.dart_"
    "sqlite3_malloc(s.gk(a)+b)')";

StackTrace _wasmTrace() => StackTrace.fromString(
  [
    for (var i = 0; i < 40; i++) 'unparsed       889@wasm-function[889]',
  ].join('\n'),
);

void main() {
  group('isWasmEngineTrap', () {
    test('a WebAssembly RuntimeError is a trap, in either browser wording', () {
      expect(isWasmEngineTrap(const _JsError(_safariTrap)), isTrue);
      expect(
        isWasmEngineTrap(
          const _JsError('RuntimeError: memory access out of bounds'),
        ),
        isTrue,
      );
      expect(isWasmEngineTrap(_safariTrap), isTrue, reason: 'as a string');
    });

    test('a trap is found behind a failed rollback, as either cause', () {
      expect(
        isWasmEngineTrap(
          CouldNotRollBackException(
            const _JsError(_safariTrap),
            _wasmTrace(),
            StateError('no rollback'),
          ),
        ),
        isTrue,
      );
      expect(
        isWasmEngineTrap(
          CouldNotRollBackException(
            StateError('constraint'),
            StackTrace.empty,
            const _JsError(_safariTrap),
          ),
        ),
        isTrue,
      );
    });

    test('ordinary failures are not traps', () {
      expect(isWasmEngineTrap(StateError('RuntimeError: later')), isFalse);
      expect(isWasmEngineTrap(const FormatException('bad json')), isFalse);
      expect(
        isWasmEngineTrap(
          const _JsError('SqliteException(19): UNIQUE constraint failed'),
        ),
        isFalse,
      );
      expect(
        isWasmEngineTrap(const _JsError('a RuntimeError: aside')),
        isFalse,
      );
    });
  });

  group('errorSummary', () {
    test('a failed rollback reads as the failure that caused it, without '
        'its stack', () {
      final summary = errorSummary(
        CouldNotRollBackException(
          const _JsError(_safariTrap),
          _wasmTrace(),
          const _JsError(_safariTrap),
        ),
      );

      expect(summary, _safariTrap);
      expect(summary, isNot(contains('wasm-function')));
      expect(summary, isNot(contains('\n')));
    });

    test('keeps the first line only', () {
      expect(
        errorSummary(const _JsError('Bad state: no folder\n#0 main.dart:1')),
        'Bad state: no folder',
      );
      expect(
        errorSummary(const _JsError('\n\n  Late line  \nnext')),
        'Late line',
      );
    });

    test('a very long line is cut with an ellipsis', () {
      final summary = errorSummary(_JsError('x' * 500));
      expect(summary.length, 201);
      expect(summary, endsWith('…'));
    });

    test('an error with no text falls back to its type', () {
      expect(errorSummary(const _JsError('   ')), '_JsError');
    });
  });
}
