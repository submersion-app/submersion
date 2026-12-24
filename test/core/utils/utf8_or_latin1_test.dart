import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/utf8_or_latin1.dart';

void main() {
  group('decodeUtf8OrLatin1 (#6035)', () {
    test('reads UTF-8 umlauts as one character each', () {
      expect(decodeUtf8OrLatin1(utf8.encode('Mühle_Plan_1')), 'Mühle_Plan_1');
    });

    test('falls back to Latin-1 when the bytes are not valid UTF-8', () {
      expect(decodeUtf8OrLatin1(latin1.encode('Mühle')), 'Mühle');
    });

    test('leaves plain ASCII unchanged', () {
      expect(decodeUtf8OrLatin1(ascii.encode('MODE:M-P')), 'MODE:M-P');
    });

    test('reads no bytes as an empty string', () {
      expect(decodeUtf8OrLatin1(const []), '');
    });
  });
}
