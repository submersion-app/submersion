import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/cover_ranking.dart';

CoverCandidate _media(
  String id, {
  bool video = false,
  bool favorite = false,
  bool tagged = false,
  DateTime? at,
}) => CoverCandidate(
  mediaId: id,
  isVideo: video,
  isFavorite: favorite,
  hasSpeciesTag: tagged,
  takenAt: at,
);

String? _best(List<CoverCandidate> candidates) =>
    rankCovers(candidates).firstOrNull?.mediaId;

/// Which photo stands for an outing or a trip with no chosen cover (issues
/// #4898 and #6062).
void main() {
  test('a favourite beats a species tag, which beats the earliest', () {
    final early = DateTime(2026, 5, 3);
    final late = DateTime(2026, 5, 6);
    expect(
      _best([
        _media('plain', at: early),
        _media('tagged', tagged: true, at: late),
        _media('fav', favorite: true, at: late),
      ]),
      'fav',
    );
    expect(
      _best([
        _media('plain', at: early),
        _media('tagged', tagged: true, at: late),
      ]),
      'tagged',
    );
    expect(
      _best([_media('late', at: late), _media('early', at: early)]),
      'early',
    );
  });

  test('a photo comes before a video in the same tier', () {
    expect(
      _best([
        _media('clip', video: true, at: DateTime(2026, 5, 1)),
        _media('photo', at: DateTime(2026, 5, 2)),
      ]),
      'photo',
    );
  });

  test('an outing with only videos picks the earliest video', () {
    expect(
      _best([
        _media('v2', video: true, at: DateTime(2026, 5, 2)),
        _media('v1', video: true, at: DateTime(2026, 5, 1)),
      ]),
      'v1',
    );
  });

  test('a missing time sorts last, whichever way round they come', () {
    final undated = _media('undated');
    final dated = _media('dated', at: DateTime(2026, 5, 2));
    expect(_best([undated, dated]), 'dated');
    expect(_best([dated, undated]), 'dated');
  });

  test('no candidates give no cover', () {
    expect(_best(const []), isNull);
  });

  test('the whole order: tier, then photo before video, then time, then '
      'id', () {
    final early = DateTime.utc(2026, 5, 3);
    final late = DateTime.utc(2026, 5, 6);
    final ranked = rankCovers([
      _media('undated'),
      _media('b', at: late),
      _media('a', at: late),
      _media('early', at: early),
      _media('clip', video: true, at: early),
      _media('tagged', tagged: true, at: late),
      _media('favClip', favorite: true, video: true, at: early),
      _media('fav', favorite: true, at: late),
    ]);
    expect(
      [for (final c in ranked) c.mediaId],
      ['fav', 'favClip', 'tagged', 'early', 'a', 'b', 'undated', 'clip'],
    );
  });

  test('a candidate copies with changes', () {
    final media = _media('m');
    expect(media.copyWith(isFavorite: true).isFavorite, isTrue);
    expect(media.copyWith(isFavorite: true).mediaId, 'm');
    expect(media.copyWith(hasSpeciesTag: true).isFavorite, isFalse);
  });
}
