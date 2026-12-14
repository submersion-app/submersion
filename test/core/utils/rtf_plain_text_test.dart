import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/rtf_plain_text.dart';

/// The comment from the logbook in issue #5754, as Diving Log 6.0 stored it.
const _divingLogComment =
    r'{\rtf1\ansi\ansicpg1252\uc1\htmautsp\deff2{\fonttbl{\f0\fcharset0 '
    r'Times New Roman;}{\f2\fcharset0 Segoe UI;}{\f3\fcharset0 Microsoft '
    r'Sans Serif;}}'
    '\r\n'
    r'{\colortbl\red0\green0\blue0;\red255\green255\blue255;}\loch\hich'
    r'\dbch\pard\plain\ltrpar\itap0{\lang1033\fs24\f3\cf0 \cf0\ql{\f3 '
    r"{\lang1031\ltrch Graue Riffhaie, Wei\'dfspitzen Riffhaie, "
    r"Schwarzsitzen Riffhai, Mur\'e4ne, Schildkr\'f6ten.}"
    '\r\n'
    r'\li0\ri0\sa0\sb0\fi0\ql\par}'
    '\r\n}\r\n}';

const _divingLogText =
    'Graue Riffhaie, Wei\u00dfspitzen Riffhaie, Schwarzsitzen Riffhai, '
    'Mur\u00e4ne, Schildkr\u00f6ten.';

void main() {
  group('rtfToPlainText', () {
    test('reads the Diving Log comment from issue #5754', () {
      expect(rtfToPlainText(_divingLogComment), _divingLogText);
    });

    test('turns paragraphs and line breaks into newlines', () {
      expect(
        rtfToPlainText(r'{\rtf1\ansi First\par Second\line Third\par}'),
        'First\nSecond\nThird',
      );
    });

    test('turns a tab into a tab', () {
      expect(rtfToPlainText(r'{\rtf1 a\tab b}'), 'a\tb');
    });

    test('ignores line breaks in the RTF source', () {
      expect(rtfToPlainText('{\\rtf1 one\r\ntwo\ntwo}'), 'onetwotwo');
    });

    test('keeps escaped braces and backslashes', () {
      expect(rtfToPlainText(r'{\rtf1 a\{b\}c\\d}'), r'a{b}c\d');
    });

    test('reads Windows-1252 bytes that Latin-1 would get wrong', () {
      expect(
        rtfToPlainText(r"{\rtf1\ansi\ansicpg1252 \'80 \'93x\'94 \'96}"),
        '\u20ac \u201cx\u201d \u2013',
      );
    });

    test('reads bytes in the code page the document declares', () {
      // Polish: \'b9 is "a ogonek" in Windows-1250.
      expect(rtfToPlainText(r"{\rtf1\ansi\ansicpg1250 Ry\'b9}"), 'Ry\u0105');
    });

    test('reads a charset 0 font in the document code page', () {
      // Polish: \'b9 in Windows-1250, in a font that declares ANSI.
      expect(
        rtfToPlainText(
          r"{\rtf1\ansi\ansicpg1250{\fonttbl{\f0\fcharset0 Arial;}}\f0 Ry\'b9}",
        ),
        'Ry${String.fromCharCode(0x105)}',
      );
    });

    test('reads bytes in the code page of the current font', () {
      // A Cyrillic font (charset 204, Windows-1251) in a 1252 document.
      expect(
        rtfToPlainText(
          r'{\rtf1\ansi\ansicpg1252{\fonttbl{\f0\fcharset0 Arial;}'
          r"{\f1\fcharset204 Arial CYR;}}\f0 Wei\'df {\f1 \'cc\'ee\'f0\'e5}}",
        ),
        'Wei\u00df \u041c\u043e\u0440\u0435',
      );
    });

    test('reads a Unicode escape and skips its fallback character', () {
      expect(
        rtfToPlainText(r'{\rtf1\uc1 Euro \u8364? and \u-3913?.}'),
        'Euro \u20ac and \uf0b7.',
      );
    });

    test('skips as many fallback characters as \\uc says', () {
      expect(rtfToPlainText(r"{\rtf1\uc2 x\u8364\'80\'80y}"), 'x\u20acy');
      expect(rtfToPlainText(r'{\rtf1\uc0 x\u8364 y}'), 'x\u20acy');
    });

    test('drops ignorable destinations and field instructions', () {
      expect(
        rtfToPlainText(
          r'{\rtf1{\*\generator Riched20 10.0;}{\info{\title T}}'
          r'{\stylesheet{\s0 Normal;}}'
          r'{\field{\*\fldinst HYPERLINK "https://x"}{\fldrslt link}} end}',
        ),
        'link end',
      );
    });

    test('names the typographic symbols RTF spells as words', () {
      expect(
        rtfToPlainText(
          r'{\rtf1 \lquote a\rquote  \ldblquote b\rdblquote  c\endash d'
          r'\emdash e\bullet}',
        ),
        '\u2018a\u2019 \u201cb\u201d c\u2013d\u2014e\u2022',
      );
    });

    test('reads a truncated document as far as it goes', () {
      expect(rtfToPlainText(r'{\rtf1\ansi Half a comm'), 'Half a comm');
    });

    group('a malformed escape is dropped, never thrown on', () {
      // Built at run time: the backslash-u sequences here are not valid
      // characters, which is the point.
      final bs = String.fromCharCode(92);

      test('a byte escape with a sign', () {
        expect(rtfToPlainText('{${bs}rtf1 a$bs\'-1b}'), 'a-1b');
      });

      test('a Unicode escape below the 16-bit range', () {
        expect(rtfToPlainText('{${bs}rtf1 x${bs}u-70000?y}'), 'xy');
      });

      test('a Unicode escape past the last code point', () {
        expect(rtfToPlainText('{${bs}rtf1 x${bs}u2000000?y}'), 'xy');
      });
    });

    test('leaves out text marked hidden', () {
      expect(
        rtfToPlainText(r'{\rtf1 See {\v https://x.test}site}'),
        'See site',
      );
      expect(rtfToPlainText(r'{\rtf1 a \v b\v0 c}'), 'a c');
      expect(rtfToPlainText(r'{\rtf1 a \v b\plain  c}'), 'a  c');
    });

    test('returns text that is not RTF unchanged', () {
      expect(rtfToPlainText('Just text'), 'Just text');
    });
  });

  group('replaceEmbeddedRtf', () {
    test('keeps the lines written before and after the RTF', () {
      expect(
        replaceEmbeddedRtf('Water type: Chlorinated\n$_divingLogComment'),
        'Water type: Chlorinated\n$_divingLogText',
      );
      expect(
        replaceEmbeddedRtf('$_divingLogComment\n\nSuit: Nassanzug'),
        '$_divingLogText\n\nSuit: Nassanzug',
      );
    });

    test('replaces each RTF document in the text', () {
      expect(
        replaceEmbeddedRtf(
          r'{\rtf1 one}'
          '\n'
          r'{\rtf1 two\par}',
        ),
        'one\ntwo',
      );
    });

    test('finds the end of a document past escaped braces', () {
      expect(replaceEmbeddedRtf(r'{\rtf1 a\}b} tail'), 'a}b tail');
    });

    test('finds the end of a document past a binary payload', () {
      expect(
        replaceEmbeddedRtf(r'{\rtf1 a{\*\pict\bin3 }}}}b} tail'),
        'ab tail',
      );
    });

    test('returns the same string when there is no RTF', () {
      const text = 'Plain notes with a {brace} and a \\ backslash';
      expect(identical(replaceEmbeddedRtf(text), text), isTrue);
    });

    test('changes nothing more when applied twice', () {
      final once = replaceEmbeddedRtf('A\n$_divingLogComment\nB');
      expect(replaceEmbeddedRtf(once), once);
    });

    test('says whether a text holds an RTF document', () {
      expect(containsRtf('Notes\n{\\rtf1 x}'), isTrue);
      expect(containsRtf('Notes about rtf files'), isFalse);
    });
  });
}
