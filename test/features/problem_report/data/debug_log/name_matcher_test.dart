import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';

String masked(String text, List<KnownName> names) =>
    NameMatcher(names).mask(text);

KnownName person(String text) => (kind: NameKind.person, text: text);
KnownName site(String text) => (kind: NameKind.site, text: text);

void main() {
  test('takes whole words in any case', () {
    final names = [person('Ann'), site('Blue Hole')];
    expect(
      masked('ANN at blue hole, not Annual or JoAnn; ann_2', names),
      '[diver 1] at [site 1], not Annual or JoAnn; [diver 1]_2',
    );
  });

  test('the longest name wins', () {
    final names = [site('Blue Hole'), site('Blue Hole Dahab'), person('Dahab')];
    expect(
      masked('Blue Hole Dahab, Blue Hole, Dahab', names),
      '[site 1], [site 2], [diver 1]',
    );
  });

  test('the same name always has the same label', () {
    final matcher = NameMatcher([person('Ann'), person('Bob'), site('ann')]);
    expect(matcher.mask('Bob, Ann'), '[diver 1], [diver 2]');
    expect(matcher.mask('ann, BOB'), '[diver 2], [diver 1]');
  });

  test('accents do not matter, however they are written', () {
    final names = [person('José Müller')];
    for (final text in [
      'José Müller',
      'Jose\u0301 Mu\u0308ller',
      'JOSE MULLER',
    ]) {
      expect(masked('by $text!', names), 'by [diver 1]!');
    }
    expect(masked('by José', [person('Jose\u0301')]), 'by [diver 1]');
  });

  test('scripts without spaces match anywhere from two characters', () {
    final names = [person('山田'), person('水'), person('สมชาย'), person('김철수')];
    expect(masked('山田さんと水', names), '[diver 1]さんと水');
    expect(masked('กับสมชายวันนี้', names), 'กับ[diver 1]วันนี้');
    expect(masked('김철수가', names), '[diver 1]가');
    expect(masked('Ann山田', [person('Ann')]), '[diver 1]山田');
  });

  test('short names and short numbers stay', () {
    final names = [
      person('Al'),
      site('  '),
      site('12'),
      site('2026'),
      site('...'),
    ];
    expect(
      masked('Al dived 12 times in 2026...', names),
      'Al dived 12 times in 2026...',
    );
    expect(masked('serial 48213 ok', [site('48213')]), 'serial [site 1] ok');
  });

  test('punctuation around a name does not matter', () {
    expect(
      masked('at "Thistlegorm (S)" now', [site('(Thistlegorm (S))')]),
      'at "[site 1])" now',
    );
    expect(masked("O'Brien's", [person("O'Brien")]), "[diver 1]'s");
  });

  test('1 MB with 10,000 names', () {
    final random = Random(1);
    String word() => String.fromCharCodes([
      for (var i = 0; i < 3 + random.nextInt(6); i++) 97 + random.nextInt(26),
    ]);
    final names = [
      for (var i = 0; i < 10000; i++) site('Blue ${word()} ${word()}'),
    ];
    final text = List.generate(
      200000,
      (i) => i % 9 == 0 ? 'blue' : word(),
    ).join(' ');
    expect(text.length, greaterThan(1000000));
    final watch = Stopwatch()..start();
    masked(text, names);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
