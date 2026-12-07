import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/media_scrubber_details.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_groupers.dart';
import 'package:submersion/shared/widgets/list_scrubber/scrubber_marker.dart';

MediaScrubberEntry _e(
  String id, {
  DateTime? at,
  bool favorite = false,
  String? diveId,
}) => MediaScrubberEntry(
  id: id,
  takenAt: at ?? DateTime.utc(2026, 3, 4),
  isFavorite: favorite,
  diveId: diveId,
);

MediaLibraryEntry _row(
  String id,
  DateTime at, {
  String? diveId,
  String? siteId,
}) => MediaLibraryEntry(
  item: MediaItem(
    id: id,
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.localFile,
    filePath: id,
    diveId: diveId,
    siteId: siteId,
    takenAt: at,
    createdAt: at,
    updatedAt: at,
  ),
);

/// The Library scrubber's ticks, stripes and bars (issue #5449).
void main() {
  test('favourites are ticked at their slots', () {
    expect(
      mediaScrubberFavoriteSlots([
        _e('a', favorite: true),
        _e('b'),
        _e('c', favorite: true),
      ]),
      [0, 2],
    );
  });

  test('a stripe per run of one dive, broken by a photo with none', () {
    const color = Colors.teal;
    expect(
      mediaScrubberDiveRuns([
        _e('a', diveId: 'd1'),
        _e('b', diveId: 'd1'),
        _e('c'),
        _e('d', diveId: 'd1'),
        _e('e', diveId: 'd2'),
        _e('f', diveId: 'd2'),
      ], color),
      const [
        ScrubberSegment(firstSlot: 0, lastSlot: 1, color: color),
        ScrubberSegment(firstSlot: 3, lastSlot: 3, color: color),
        ScrubberSegment(firstSlot: 4, lastSlot: 5, color: color),
      ],
    );
  });

  test('a bar per run of one month, counting its photos', () {
    expect(
      mediaScrubberMonthBins([
        _e('a', at: DateTime.utc(2026, 3, 30)),
        _e('b', at: DateTime.utc(2026, 3, 1)),
        _e('c', at: DateTime.utc(2026, 2, 28)),
      ]),
      const [
        ScrubberDensityBin(firstSlot: 0, lastSlot: 1, count: 2),
        ScrubberDensityBin(firstSlot: 2, lastSlot: 2, count: 1),
      ],
    );
  });

  // Slot i of the index labels loaded entry i only while the grouped views
  // keep the page order the index shares.
  test('the grouped views keep page order', () {
    final byDivePage = [
      _row('a', DateTime.utc(2026, 3, 2), diveId: 'd2'),
      _row('b', DateTime.utc(2026, 3, 1), diveId: 'd2'),
      _row('c', DateTime.utc(2026, 2, 1), diveId: 'd1'),
      _row('d', DateTime.utc(2026, 4, 1), siteId: 's1'),
      _row('e', DateTime.utc(2026, 5, 1)),
      _row('f', DateTime.utc(2026, 1, 1)),
    ];
    expect([for (final g in groupByDive(byDivePage)) ...g.entries], byDivePage);

    final timelinePage = [
      _row('a', DateTime.utc(2026, 3, 2, 10)),
      _row('b', DateTime.utc(2026, 3, 2, 9)),
      _row('c', DateTime.utc(2026, 3, 1, 23)),
      _row('d', DateTime.utc(2025, 12, 31)),
    ];
    expect([
      for (final g in groupByTimeline(timelinePage)) ...g.entries,
    ], timelinePage);
  });
}
