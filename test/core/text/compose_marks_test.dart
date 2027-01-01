import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/text/compose_marks.dart';

void main() {
  test('joins a kana letter and its mark', () {
    for (final (parts, whole) in [
      ('\u304B\u3099', '\u304C'), // ga
      ('\u3061\u3099', '\u3062'), // di
      ('\u3064\u3099', '\u3065'), // du
      ('\u3068\u3099', '\u3069'), // do
      ('\u307B\u3099', '\u307C'), // bo
      ('\u307B\u309A', '\u307D'), // po
      ('\u30C6\u3099', '\u30C7'), // de
      ('\u30DB\u3099', '\u30DC'), // bo
      ('\u30DB\u309A', '\u30DD'), // po
      ('\u30A6\u3099', '\u30F4'), // vu
      ('\u30F2\u3099', '\u30FA'), // vo
      ('\u30FD\u3099', '\u30FE'), // iteration mark
    ]) {
      expect(composeMarks(parts), whole);
    }
  });

  test('joins an Arabic letter and its hamza or madda', () {
    expect(composeMarks('\u0627\u0653'), '\u0622');
    expect(composeMarks('\u0627\u0654'), '\u0623');
    expect(composeMarks('\u0627\u0655'), '\u0625');
    expect(composeMarks('\u0648\u0654'), '\u0624');
    expect(composeMarks('\u064A\u0654'), '\u0626');
  });

  test('leaves everything else as it is', () {
    for (final text in ['', 'Night', 'e\u0301', '\u3099', '\u3042\u3099']) {
      expect(composeMarks(text), text);
    }
  });
}
