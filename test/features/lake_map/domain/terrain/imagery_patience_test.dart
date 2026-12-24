import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/imagery_patience.dart';

void main() {
  const limit = Duration(milliseconds: 800);
  const quick = Duration(milliseconds: 200), late = Duration(seconds: 3);

  test('new terrain waits for its map tile at first', () {
    expect(ImageryPatience(limit).waits, isTrue);
  });

  test('after a map tile missed the wait, no terrain waits', () {
    final patience = ImageryPatience(limit)..missed();
    expect(patience.waits, isFalse);
  });

  test('a map tile that comes late does not bring the wait back', () {
    final patience = ImageryPatience(limit)
      ..missed()
      ..loaded(late);
    expect(patience.waits, isFalse);
  });

  test('a map tile that comes in time brings the wait back', () {
    final patience = ImageryPatience(limit)
      ..missed()
      ..loaded(quick);
    expect(patience.waits, isTrue);
  });

  test('a map tile just within the limit counts as in time', () {
    final patience = ImageryPatience(limit)
      ..missed()
      ..loaded(limit);
    expect(patience.waits, isTrue);
  });

  test('another map source starts with the wait again', () {
    final patience = ImageryPatience(limit)
      ..missed()
      ..reset();
    expect(patience.waits, isTrue);
  });
}
