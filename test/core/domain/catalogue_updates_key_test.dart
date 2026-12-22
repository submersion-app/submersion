import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/catalogue_seen.dart';

/// The key a review row's corrections are remembered by (issue #5218).
void main() {
  test('a value that looks like two entries is not two entries', () {
    expect(
      catalogueUpdatesKey({'description': 'foo,website=bar'}),
      isNot(catalogueUpdatesKey({'description': 'foo', 'website': 'bar'})),
    );
  });

  test('the order the fields come in does not matter', () {
    expect(
      catalogueUpdatesKey({'b': 1.0, 'a': 'x'}),
      catalogueUpdatesKey({'a': 'x', 'b': 1.0}),
    );
  });

  test('another new value is another key, lists included', () {
    expect(
      catalogueUpdatesKey({
        'depth': [null, 22.0],
      }),
      isNot(
        catalogueUpdatesKey({
          'depth': [null, 25.0],
        }),
      ),
    );
    expect(catalogueUpdatesKey({}), catalogueUpdatesKey({}));
  });
}
