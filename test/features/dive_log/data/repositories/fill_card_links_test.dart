import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/repositories/fill_card_links.dart';

/// Which card and count a tank write stores (issue #6093).
void main() {
  const check = FillCardLinkCheck(
    existing: {'mine', 'theirs'},
    visible: {'mine'},
  );

  test('no card stores no count', () {
    expect(check.resolve(cardId: null, fills: 3), (cardId: null, fills: null));
  });

  test('a card always takes at least one fill', () {
    for (final (fills, stored) in [(null, 1), (0, 1), (-4, 1), (2, 2)]) {
      expect(check.resolve(cardId: 'mine', fills: fills), (
        cardId: 'mine',
        fills: stored,
      ));
    }
  });

  test('a new link needs a card the diver can see', () {
    const none = (cardId: null, fills: null);
    expect(check.resolve(cardId: 'theirs', fills: 1), none);
    expect(check.resolve(cardId: 'gone', fills: 1), none);
    // A link moved from one card to another is new too.
    expect(check.resolve(cardId: 'theirs', fills: 1, stored: 'mine'), none);
  });

  test('a stored link outlives the diver losing sight of the card', () {
    expect(check.resolve(cardId: 'theirs', fills: 2, stored: 'theirs'), (
      cardId: 'theirs',
      fills: 2,
    ));
  });

  test('a stored link does not outlive the card', () {
    expect(check.resolve(cardId: 'gone', fills: 1, stored: 'gone'), (
      cardId: null,
      fills: null,
    ));
  });
}
