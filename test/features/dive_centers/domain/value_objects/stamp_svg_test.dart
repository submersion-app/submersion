import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';

void main() {
  const ns = 'xmlns="http://www.w3.org/2000/svg"';
  const path =
      '<path d="M0 0L10 0L10 10Z" fill="#1a3a8a" fill-rule="evenodd"/>';

  String svg({String attrs = 'viewBox="0 0 10 10"', String body = path}) =>
      '<svg $ns $attrs>$body</svg>';

  group('StampSvg.parse accepts', () {
    test('a document shaped like the vectorizer writes it', () {
      final stamp = StampSvg.parse(svg());

      expect(stamp, isNotNull);
      expect(stamp!.source, svg());
      expect(stamp.inkColor, 0xFF1A3A8A);
      expect(stamp.viewBox, (minX: 0.0, minY: 0.0, width: 10.0, height: 10.0));
    });

    test('several paths in one ink, with whitespace between them', () {
      const body = '$path\n  $path\n';
      expect(StampSvg.parse(svg(body: body)), isNotNull);
    });

    test('decimals, negatives and exponents in the path and the viewBox', () {
      const d = '<path d="M-1.5 2.25L1e1 0,3.5 4.5z" fill="#000000"/>';
      final stamp = StampSvg.parse(
        svg(attrs: 'viewBox="-2.5 -1 12.75 8"', body: d),
      );
      expect(stamp, isNotNull);
      expect(stamp!.viewBox.minX, -2.5);
      expect(stamp.viewBox.width, 12.75);
    });

    for (final d in [
      'M0 0L20 0L20 20L0 20ZM5 5L5 15L15 15L15 5Z',
      'M0 0 10 0 10 10z',
      ' M 0,0 L 10 , 0\n10 10 Z ',
      'm1 1l2-3.5.5 4Z',
      'M0 0L100000 -100000',
    ]) {
      test('the path data "$d"', () {
        final body = '<path d="$d" fill="#000000"/>';
        expect(StampSvg.parse(svg(body: body)), isNotNull);
      });
    }
  });

  group('StampSvg.withInk', () {
    test('repaints every path in the new ink and stays valid', () {
      const two = '$path\n$path';
      final stamp = StampSvg.parse(svg(body: two))!.withInk(0xFFB3261E);

      expect(stamp.inkColor, 0xFFB3261E);
      expect('fill="#b3261e"'.allMatches(stamp.source), hasLength(2));
      expect(stamp.source, isNot(contains('#1a3a8a')));
      expect(StampSvg.parse(stamp.source)?.inkColor, 0xFFB3261E);
    });
  });

  group('StampSvg.parse rejects', () {
    final cases = <String, String>{
      'empty text': '',
      'not XML': 'stamp',
      'another root element': '<g $ns>$path</g>',
      'a script element': svg(body: '$path<script>alert(1)</script>'),
      'a script hidden in a path child': svg(
        body: '<path d="M0 0L1 1Z" fill="#000000"><script/></path>',
      ),
      'an image element': svg(body: '<image href="https://x.invalid/a.png"/>'),
      'a use element': svg(body: '<use href="#a"/>'),
      'a style element': svg(body: '<style>path{fill:red}</style>$path'),
      'an href on a path': svg(
        body: '<path d="M0 0L1 1Z" fill="#000000" href="#x"/>',
      ),
      'an xlink:href on the root': svg(
        attrs:
            'viewBox="0 0 10 10" '
            'xmlns:xlink="http://www.w3.org/1999/xlink" xlink:href="#a"',
      ),
      'an event handler on the root': svg(
        attrs: 'viewBox="0 0 10 10" onload="alert(1)"',
      ),
      'a style attribute': svg(
        body: '<path d="M0 0L1 1Z" fill="#000000" style="fill:red"/>',
      ),
      'a doctype with an entity': '<!DOCTYPE svg [<!ENTITY x "y">]>${svg()}',
      'a processing instruction': '<?xml-stylesheet href="a.css"?>${svg()}',
      'a comment': svg(body: '<!-- note -->$path'),
      'text inside the svg': svg(body: 'hello$path'),
      'a named colour': svg(body: '<path d="M0 0L1 1Z" fill="red"/>'),
      'a short hex colour': svg(body: '<path d="M0 0L1 1Z" fill="#abc"/>'),
      'a url fill': svg(body: '<path d="M0 0L1 1Z" fill="url(#g)"/>'),
      'two ink colours': svg(
        body:
            '<path d="M0 0L1 1Z" fill="#000000"/>'
            '<path d="M0 0L1 1Z" fill="#ff0000"/>',
      ),
      'a curve command': svg(
        body: '<path d="M0 0C1 1 2 2 3 3Z" fill="#000000"/>',
      ),
      'letters in the path data': svg(
        body: '<path d="M0 0Ljavascript" fill="#000000"/>',
      ),
      'an unknown fill rule': svg(
        body: '<path d="M0 0L1 1Z" fill="#000000" fill-rule="x"/>',
      ),
      'no path': svg(body: ''),
      'a path without data': svg(body: '<path fill="#000000"/>'),
      'no viewBox': svg(attrs: ''),
      'a viewBox with three numbers': svg(attrs: 'viewBox="0 0 10"'),
      'a viewBox with zero width': svg(attrs: 'viewBox="0 0 0 10"'),
      'a viewBox with an exponent': svg(attrs: 'viewBox="0 0 1e+2 10"'),
      'a viewBox too thin to scale': svg(attrs: 'viewBox="0 0 0.0001 10"'),
      'a viewBox out of range': svg(attrs: 'viewBox="0 0 10 100001"'),
      'a viewBox with text': svg(attrs: 'viewBox="0 0 ten 10"'),
      'a foreign namespace':
          '<svg xmlns="http://example.invalid" '
          'viewBox="0 0 10 10">$path</svg>',
    };

    // A PDF export throws on each of these, so one such stamp would cost the
    // diver the whole logbook.
    for (final d in [
      ' ',
      'e',
      'M',
      'Z',
      '1 2 3',
      'L1 1Z',
      'M1 1',
      'M1 1Z',
      'M1 1L5',
      'M1 1L5 5 5',
      'M0 0L1 1ZL2 2',
      'M0 0L1 1ZZ',
      'M0 0L1. 1Z',
      'M0 0L1,,1Z',
      'M,0 0L1 1Z',
      'M-..- 1',
      'M0 0Leee 1Z',
      'M0 0L1e 1Z',
      'M0 0L1e55 1Z',
      'M0 0L1e-99 1Z',
      'M1e999 0L1 1Z',
      'M0 0L100001 1Z',
      'M0 0L${'9' * 400} 1Z',
      'M0\u00a00L1 1Z',
    ]) {
      final shown = d.length > 30 ? '${d.substring(0, 30)}...' : d;
      test('the malformed path data "$shown"', () {
        final body = '<path d="$d" fill="#000000"/>';
        expect(StampSvg.parse(svg(body: body)), isNull);
      });
    }

    for (final entry in cases.entries) {
      test(entry.key, () {
        expect(StampSvg.parse(entry.value), isNull);
      });
    }

    test('a document over the size cap', () {
      final points = List.filled(StampSvg.maxBytes ~/ 3, 'L1 1').join();
      final big = svg(body: '<path d="M0 0${points}Z" fill="#000000"/>');

      expect(big.length, greaterThan(StampSvg.maxBytes));
      expect(StampSvg.parse(big), isNull);
    });
  });
}
