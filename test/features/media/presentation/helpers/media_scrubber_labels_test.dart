import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/presentation/helpers/media_scrubber_labels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/utils/byte_format.dart';

const _units = UnitFormatter(AppSettings());

MediaScrubberEntry _e(
  String id, {
  DateTime? at,
  String? name,
  int? size,
  String? diveId,
  int? number,
  String? site,
  DateTime? diveDate,
  String? tripId,
  String? trip,
  String? siteId,
  String? attachedSite,
  String? equipmentId,
  String? equipment,
  String? diveCenterId,
  String? diveCenter,
}) => MediaScrubberEntry(
  id: id,
  takenAt: at ?? DateTime.utc(2026, 3, 4, 10),
  fileName: name,
  fileSize: size,
  diveId: diveId,
  diveNumber: number,
  siteName: site,
  diveDateTime: diveDate,
  tripId: tripId,
  attachedTripName: trip,
  siteId: siteId,
  attachedSiteName: attachedSite,
  equipmentId: equipmentId,
  attachedEquipmentName: equipment,
  diveCenterId: diveCenterId,
  attachedDiveCenterName: diveCenter,
);

/// The Library's scrubber labels follow the order the grid is in: the view
/// and the sort (issue #5449).
void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await initializeDateFormatting('en');
  });

  String value(
    MediaScrubberEntry e,
    MediaScrubberView view, [
    MediaSortField field = MediaSortField.dateTaken,
  ]) => mediaScrubberValue(e, view, field, units: _units, l10n: l10n);

  String? detail(
    MediaScrubberEntry e,
    MediaScrubberView view, [
    MediaSortField field = MediaSortField.dateTaken,
  ]) => mediaScrubberDetail(e, view, field, units: _units, l10n: l10n);

  List<(int, String)> markers(
    List<MediaScrubberEntry> entries,
    MediaScrubberView view,
    MediaSortField field, {
    SortDirection direction = SortDirection.ascending,
  }) => [
    for (final m in mediaScrubberMarkers(
      entries,
      view,
      field,
      direction: direction,
      units: _units,
      l10n: l10n,
    ))
      (m.slot, m.label),
  ];

  group('values and details', () {
    final dived = _e(
      'a',
      at: DateTime.utc(2025, 6, 10, 9),
      name: 'IMG_0001.jpg',
      size: 3 * 1048576,
      diveId: 'd',
      number: 412,
      site: 'Blue Hole',
      diveDate: DateTime.utc(2025, 6, 10),
    );

    test('Grid by date: the date, and the dive under it', () {
      expect(
        value(dived, MediaScrubberView.grid),
        _units.formatDate(DateTime.utc(2025, 6, 10, 9)),
      );
      expect(detail(dived, MediaScrubberView.grid), '#412 · Blue Hole');
      expect(detail(_e('b'), MediaScrubberView.grid), isNull);
    });

    test('Grid by name: the file name, and the path\'s last part for none', () {
      expect(
        value(dived, MediaScrubberView.grid, MediaSortField.fileName),
        'IMG_0001.jpg',
      );
      expect(
        value(
          _e('b', name: '/photos/2025/DSC_9.ARW'),
          MediaScrubberView.grid,
          MediaSortField.fileName,
        ),
        'DSC_9.ARW',
      );
      expect(
        value(_e('c'), MediaScrubberView.grid, MediaSortField.fileName),
        '--',
      );
      expect(
        detail(dived, MediaScrubberView.grid, MediaSortField.fileName),
        isNull,
      );
    });

    test('Grid by size: the size, or a dash before hashing', () {
      expect(
        value(dived, MediaScrubberView.grid, MediaSortField.fileSize),
        formatBytes(3 * 1048576),
      );
      expect(
        value(_e('b'), MediaScrubberView.grid, MediaSortField.fileSize),
        '--',
      );
    });

    test('By dive: the group header, and the dive date under a dive', () {
      expect(value(dived, MediaScrubberView.byDive), '#412 · Blue Hole');
      expect(
        detail(dived, MediaScrubberView.byDive),
        _units.formatDate(DateTime.utc(2025, 6, 10)),
      );
      // A trip's own photos group under the trip, before any site.
      expect(
        value(
          _e('t', tripId: 't1', trip: 'Bonaire 2025', siteId: 's1'),
          MediaScrubberView.byDive,
        ),
        l10n.media_library_tripHeader('Bonaire 2025'),
      );
      expect(
        value(_e('t', tripId: 't1'), MediaScrubberView.byDive),
        l10n.media_library_filter_trip,
      );
      expect(
        value(
          _e('s', siteId: 's1', attachedSite: 'Salt Pier'),
          MediaScrubberView.byDive,
        ),
        l10n.media_library_siteHeader('Salt Pier'),
      );
      expect(
        value(
          _e('g', equipmentId: 'g1', equipment: 'Housing'),
          MediaScrubberView.byDive,
        ),
        l10n.media_library_equipmentHeader('Housing'),
      );
      expect(
        value(
          _e('c', diveCenterId: 'c1', diveCenter: 'Buddy Dive'),
          MediaScrubberView.byDive,
          MediaSortField.fileName,
        ),
        l10n.media_library_diveCenterHeader('Buddy Dive'),
      );
      expect(
        value(_e('u'), MediaScrubberView.byDive),
        l10n.media_library_unlinkedHeader,
      );
      expect(detail(_e('u'), MediaScrubberView.byDive), isNull);
    });

    test('By dive: a dive named by its date alone gives no second date', () {
      final dated = _e('d', diveId: 'd9', diveDate: DateTime.utc(2025, 6, 10));
      expect(
        value(dated, MediaScrubberView.byDive),
        _units.formatDate(DateTime.utc(2025, 6, 10)),
      );
      expect(detail(dated, MediaScrubberView.byDive), isNull);
    });

    test('Timeline: the day, whatever the sort', () {
      expect(
        value(dived, MediaScrubberView.timeline, MediaSortField.fileSize),
        _units.formatDate(DateTime.utc(2025, 6, 10)),
      );
      expect(detail(dived, MediaScrubberView.timeline), isNull);
    });
  });

  group('markers', () {
    test('a span of years marks years, at run ends when descending', () {
      final entries = [
        _e('a', at: DateTime.utc(2026, 2)),
        _e('b', at: DateTime.utc(2025, 9)),
        _e('c', at: DateTime.utc(2025, 1)),
        _e('d', at: DateTime.utc(2023, 5)),
      ];
      expect(
        markers(
          entries,
          MediaScrubberView.grid,
          MediaSortField.dateTaken,
          direction: SortDirection.descending,
        ),
        [(0, '2026'), (2, '2025'), (3, '2023')],
      );
    });

    test('a short span marks months, the year on each year\'s first', () {
      final entries = [
        _e('a', at: DateTime.utc(2025, 11, 3)),
        _e('b', at: DateTime.utc(2025, 12, 3)),
        _e('c', at: DateTime.utc(2026, 1, 3)),
      ];
      expect(
        markers(entries, MediaScrubberView.timeline, MediaSortField.dateTaken),
        [
          (0, _units.formatMonthYear(DateTime.utc(2025, 11))),
          (1, _units.formatMonthOnly(DateTime.utc(2025, 12))),
          (2, _units.formatMonthYear(DateTime.utc(2026, 1))),
        ],
      );
    });

    // Under any sort but date the timeline's days run newest first, so its
    // markers sit at each run's end, whatever the sort's own direction.
    test('Timeline under another sort marks run ends', () {
      final entries = [
        _e('a', at: DateTime.utc(2026, 2)),
        _e('b', at: DateTime.utc(2025, 9)),
        _e('c', at: DateTime.utc(2025, 1)),
        _e('d', at: DateTime.utc(2023, 5)),
      ];
      expect(
        markers(entries, MediaScrubberView.timeline, MediaSortField.fileName),
        [(0, '2026'), (2, '2025'), (3, '2023')],
      );
    });

    test('names mark first letters, folded, with digits and symbols as #', () {
      final entries = [
        _e('a', name: '9 lives.jpg'),
        _e('b', name: '_x.jpg'),
        _e('c', name: 'alpha.jpg'),
        _e('d', name: 'Apex.jpg'),
        _e('e', name: 'bravo.jpg'),
      ];
      expect(
        markers(entries, MediaScrubberView.grid, MediaSortField.fileName),
        [(0, '#'), (2, 'A'), (4, 'B')],
      );
    });

    test('sizes mark steps picked by the range, skipping unknown sizes', () {
      const mb = 1048576;
      final entries = [
        _e('a'),
        _e('b', size: mb ~/ 2),
        _e('c', size: 3 * mb),
        _e('d', size: 3 * mb + 5),
        _e('e', size: 8 * mb),
      ];
      expect(
        markers(entries, MediaScrubberView.grid, MediaSortField.fileSize),
        [
          (1, formatBytes(0)),
          (2, formatBytes(3 * mb)),
          (4, formatBytes(8 * mb)),
        ],
      );
      final wide = [_e('a', size: 2 * mb), _e('b', size: 60 * mb)];
      expect(markers(wide, MediaScrubberView.grid, MediaSortField.fileSize), [
        (0, formatBytes(0)),
        (1, formatBytes(60 * mb)),
      ]);
    });

    // A dive's marker is its number alone: the track column is narrow, and
    // the panel's value names the whole group.
    test('By dive marks each group at its first photo', () {
      final entries = [
        _e('a', diveId: 'd1', number: 2, site: 'Blue Hole'),
        _e('b', diveId: 'd1', number: 2, site: 'Blue Hole'),
        _e('c', diveId: 'd2', number: 1),
        _e('d', siteId: 's1', attachedSite: 'Salt Pier'),
        _e('e'),
      ];
      expect(
        markers(
          entries,
          MediaScrubberView.byDive,
          MediaSortField.fileName,
          direction: SortDirection.descending,
        ),
        [
          (0, '#2'),
          (2, '#1'),
          (3, l10n.media_library_siteHeader('Salt Pier')),
          (4, l10n.media_library_unlinkedHeader),
        ],
      );
    });
  });
}
