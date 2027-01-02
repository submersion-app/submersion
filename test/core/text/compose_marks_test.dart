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

  test('joins Latin, Greek and Cyrillic letters and their accents', () {
    expect(composeMarks('E\u0301preuve'), '\u00C9preuve');
    expect(composeMarks('\u0438\u0306'), '\u0439');
    expect(composeMarks('\u03B7\u0301'), '\u03AE');
    // Two marks on one letter.
    expect(composeMarks('e\u0323\u0302'), '\u1EC7');
  });

  test('joins the last letter listed for every mark', () {
    const wholes = {
      '\u0079\u0300': '\u1EF3',
      '\u01B0\u0301': '\u1EE9',
      '\u1ECD\u0302': '\u1ED9',
      '\u0079\u0303': '\u1EF9',
      '\u1E5B\u0304': '\u1E5D',
      '\u1EA1\u0306': '\u1EB7',
      '\u017F\u0307': '\u1E9B',
      '\u0074\u0308': '\u1E97',
      '\u0079\u0309': '\u1EF7',
      '\u0079\u030A': '\u1E99',
      '\u0443\u030B': '\u04F3',
      '\u0068\u030C': '\u021F',
      '\u0475\u030F': '\u0477',
      '\u0075\u0311': '\u0217',
      '\u0075\u031B': '\u01B0',
      '\u0079\u0323': '\u1EF5',
      '\u0075\u0324': '\u1E73',
      '\u0061\u0325': '\u1E01',
      '\u0074\u0326': '\u021B',
      '\u0068\u0327': '\u1E29',
      '\u006F\u0328': '\u01EB',
      '\u0075\u032D': '\u1E77',
      '\u0068\u032E': '\u1E2B',
      '\u0075\u0330': '\u1E75',
      '\u0068\u0331': '\u1E96',
      '\u0627\u0653': '\u0622',
      '\u06D2\u0654': '\u06D3',
      '\u0627\u0655': '\u0625',
      '\u30FD\u3099': '\u30FE',
      '\u30DB\u309A': '\u30DD',
    };
    for (final MapEntry(key: parts, value: whole) in wholes.entries) {
      expect(composeMarks(parts), whole, reason: whole);
    }
  });

  test('joins Hangul letters into syllables', () {
    expect(composeMarks('\u110B\u1163\u1100\u1161\u11AB'), '\uC57C\uAC04');
  });

  test('leaves everything else as it is', () {
    for (final text in ['', 'Night', 'q\u0301', '\u3099', '\u3042\u3099']) {
      expect(composeMarks(text), text);
    }
  });
}
