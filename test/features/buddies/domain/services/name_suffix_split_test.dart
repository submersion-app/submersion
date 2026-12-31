import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/services/name_suffix_split.dart';

/// A trailing bracketed hint in a buddy's name can be moved into the name
/// suffix (issue #5795).
void main() {
  test('splits a trailing bracketed part off the name', () {
    expect(splitTrailingSuffix('Test Buddy (Egypt)'), (
      name: 'Test Buddy',
      suffix: 'Egypt',
    ));
  });

  test('trims both parts', () {
    expect(splitTrailingSuffix('  Test Buddy   ( Egypt )  '), (
      name: 'Test Buddy',
      suffix: 'Egypt',
    ));
  });

  test('offers nothing for a name that is only brackets', () {
    expect(splitTrailingSuffix('(Egypt)'), isNull);
  });

  test('offers nothing for nested brackets', () {
    expect(splitTrailingSuffix('Bob (a (b))'), isNull);
  });

  test('offers nothing without brackets or with empty ones', () {
    expect(splitTrailingSuffix('Bob'), isNull);
    expect(splitTrailingSuffix('Bob ()'), isNull);
    expect(splitTrailingSuffix('Bob (  )'), isNull);
  });

  test('offers nothing when the brackets are not at the end', () {
    expect(splitTrailingSuffix('Bob (Egypt) Smith'), isNull);
  });
}
