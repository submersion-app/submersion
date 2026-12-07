import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/presentation/helpers/media_group_labels.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_groupers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/utils/byte_format.dart';
import 'package:submersion/shared/widgets/list_scrubber/scrubber_marker.dart';

/// The Library views with a scrubber (issue #5449). The Map has none.
enum MediaScrubberView { grid, byDive, timeline }

const _bytesPerMb = 1048576;

/// The value the Library's scrubber shows for [e]: what the grid is
/// ordered by in [view] under [field].
String mediaScrubberValue(
  MediaScrubberEntry e,
  MediaScrubberView view,
  MediaSortField field, {
  required UnitFormatter units,
  required AppLocalizations l10n,
}) {
  switch (view) {
    case MediaScrubberView.byDive:
      return _groupLabel(e, units, l10n);
    case MediaScrubberView.timeline:
      return units.formatDate(_dayOf(e.takenAt));
    case MediaScrubberView.grid:
      switch (field) {
        case MediaSortField.dateTaken:
          return units.formatDate(e.takenAt);
        case MediaSortField.fileName:
          final name = e.fileName;
          return name == null || name.isEmpty ? '--' : p.basename(name);
        case MediaSortField.fileSize:
          final size = e.fileSize;
          return size == null ? '--' : formatBytes(size);
      }
  }
}

/// The line under the value: a Grid date's dive, a By dive dive's date.
String? mediaScrubberDetail(
  MediaScrubberEntry e,
  MediaScrubberView view,
  MediaSortField field, {
  required UnitFormatter units,
  required AppLocalizations l10n,
}) {
  final isDive = e.diveId != null;
  switch (view) {
    case MediaScrubberView.grid:
      if (field != MediaSortField.dateTaken || !isDive) return null;
      return _diveLabel(e, units, l10n);
    case MediaScrubberView.byDive:
      final date = e.diveDateTime;
      final site = e.siteName;
      // A dive with no number or site is already named by its date.
      final namedByDate =
          e.diveNumber == null && (site == null || site.isEmpty);
      return isDive && date != null && !namedByDate
          ? units.formatDate(date)
          : null;
    case MediaScrubberView.timeline:
      return null;
  }
}

/// [repeat], when set, labels the bucket's later runs: a month marker
/// carries its year only the first time.
typedef _Bucket = ({Object key, String label, String? repeat});

/// A marker per run of the grid's order: per group in By dive, at its first
/// photo; otherwise per bucket of the sort, at the run's first slot when
/// ascending and its last when descending, so each marks a boundary, as the
/// Dives scrubber does.
List<ScrubberMarker> mediaScrubberMarkers(
  List<MediaScrubberEntry> entries,
  MediaScrubberView view,
  MediaSortField field, {
  required SortDirection direction,
  required UnitFormatter units,
  required AppLocalizations l10n,
}) {
  if (entries.isEmpty) return const [];
  final byGroup = view == MediaScrubberView.byDive;
  final bucketOf = byGroup
      ? (MediaScrubberEntry e) => (
          key: _groupKey(e),
          // A dive's number alone: the marker column is narrow, and the
          // panel's value names the whole group.
          label: e.diveId != null && e.diveNumber != null
              ? '#${e.diveNumber}'
              : _groupLabel(e, units, l10n),
          repeat: null,
        )
      : _bucketer(entries, view, field, units);
  // Timeline days run newest first under any sort but date ascending (the
  // page groups them so), whatever the sort's own direction.
  final descending = view == MediaScrubberView.timeline
      ? field != MediaSortField.dateTaken ||
            direction == SortDirection.descending
      : direction == SortDirection.descending;
  final atEnd = !byGroup && descending;
  final markers = <ScrubberMarker>[];
  final emitted = <Object>{};
  _Bucket? run;
  var runStart = 0;
  var runEnd = 0;
  void close() {
    if (run == null) return;
    final first = emitted.add(run.key);
    markers.add(
      ScrubberMarker(
        slot: atEnd ? runEnd : runStart,
        label: first ? run.label : run.repeat ?? run.label,
      ),
    );
  }

  for (var i = 0; i < entries.length; i++) {
    final bucket = bucketOf(entries[i]);
    if (bucket == null) continue;
    if (bucket.key != run?.key) {
      close();
      run = bucket;
      runStart = i;
    }
    runEnd = i;
  }
  close();
  return markers;
}

_Bucket? Function(MediaScrubberEntry) _bucketer(
  List<MediaScrubberEntry> entries,
  MediaScrubberView view,
  MediaSortField field,
  UnitFormatter units,
) {
  if (view == MediaScrubberView.timeline || field == MediaSortField.dateTaken) {
    return _dateBucketer(entries, units);
  }
  switch (field) {
    case MediaSortField.fileName:
      return (e) {
        final letter = _letterOf(e.fileName);
        return letter == null
            ? null
            : (key: letter, label: letter, repeat: null);
      };
    case MediaSortField.fileSize:
      final step = _sizeStepMb(entries);
      return (e) {
        final size = e.fileSize;
        if (size == null) return null;
        final bucket = (size / (step * _bytesPerMb)).floor();
        return (
          key: bucket,
          label: formatBytes(bucket * step * _bytesPerMb),
          repeat: null,
        );
      };
    case MediaSortField.dateTaken:
      return _dateBucketer(entries, units);
  }
}

/// Years, or months when the photos span a year or less, as the Dives
/// scrubber marks dates.
_Bucket? Function(MediaScrubberEntry) _dateBucketer(
  List<MediaScrubberEntry> entries,
  UnitFormatter units,
) {
  final years = entries.map((e) => e.takenAt.year);
  final span = years.reduce(math.max) - years.reduce(math.min);
  if (span > 1) {
    return (e) =>
        (key: e.takenAt.year, label: '${e.takenAt.year}', repeat: null);
  }
  final earliestMonth = <int, int>{};
  for (final e in entries) {
    final d = e.takenAt;
    final seen = earliestMonth[d.year];
    if (seen == null || d.month < seen) earliestMonth[d.year] = d.month;
  }
  // Formatted once per month, not once per photo.
  final byMonth = <int, _Bucket>{};
  return (e) {
    final d = e.takenAt;
    final key = d.year * 12 + d.month;
    return byMonth.putIfAbsent(key, () {
      final month = units.formatMonthOnly(d);
      return (
        key: key,
        label: earliestMonth[d.year] == d.month
            ? units.formatMonthYear(d)
            : month,
        repeat: month,
      );
    });
  };
}

/// The first character of [name], with ASCII letters folded the way the
/// name sort's `COLLATE NOCASE` folds them; anything else, a digit or a
/// symbol, is `#`.
String? _letterOf(String? name) {
  if (name == null || name.isEmpty) return null;
  final first = name.characters.first;
  final code = first.codeUnitAt(0);
  final isAsciiLetter =
      first.length == 1 &&
      ((code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A));
  return isAsciiLetter ? first.toUpperCase() : '#';
}

/// The marker step in MB for the range of the known sizes.
int _sizeStepMb(List<MediaScrubberEntry> entries) {
  final sizes = entries.map((e) => e.fileSize).whereType<int>();
  if (sizes.isEmpty) return 1;
  final rangeMb =
      (sizes.reduce(math.max) - sizes.reduce(math.min)) / _bytesPerMb;
  if (rangeMb <= 10) return 1;
  if (rangeMb <= 100) return 10;
  if (rangeMb <= 1000) return 100;
  return 1000;
}

DateTime _dayOf(DateTime at) => DateTime.utc(at.year, at.month, at.day);

/// The By dive group [e] falls in, as `groupByDive` keys it.
Object _groupKey(MediaScrubberEntry e) {
  final kind = mediaGroupKindOf(
    diveId: e.diveId,
    tripId: e.tripId,
    siteId: e.siteId,
    equipmentId: e.equipmentId,
    diveCenterId: e.diveCenterId,
  );
  return switch (kind) {
    MediaGroupKind.dive => (kind, e.diveId),
    MediaGroupKind.trip => (kind, e.tripId),
    MediaGroupKind.site => (kind, e.siteId),
    MediaGroupKind.equipment => (kind, e.equipmentId),
    MediaGroupKind.diveCenter => (kind, e.diveCenterId),
    null => 'unlinked',
  };
}

String _diveLabel(
  MediaScrubberEntry e,
  UnitFormatter units,
  AppLocalizations l10n,
) => mediaDiveGroupLabel(
  diveNumber: e.diveNumber,
  siteName: e.siteName,
  diveDateTime: e.diveDateTime,
  units: units,
  l10n: l10n,
);

/// The header the By dive view gives [e]'s group.
String _groupLabel(
  MediaScrubberEntry e,
  UnitFormatter units,
  AppLocalizations l10n,
) {
  final kind = mediaGroupKindOf(
    diveId: e.diveId,
    tripId: e.tripId,
    siteId: e.siteId,
    equipmentId: e.equipmentId,
    diveCenterId: e.diveCenterId,
  );
  return switch (kind) {
    MediaGroupKind.dive => _diveLabel(e, units, l10n),
    MediaGroupKind.trip => mediaNamedGroupLabel(
      e.attachedTripName,
      l10n.media_library_tripHeader,
      l10n.media_library_filter_trip,
    ),
    MediaGroupKind.site => mediaNamedGroupLabel(
      e.attachedSiteName,
      l10n.media_library_siteHeader,
      l10n.media_library_filter_site,
    ),
    MediaGroupKind.equipment => mediaNamedGroupLabel(
      e.attachedEquipmentName,
      l10n.media_library_equipmentHeader,
      l10n.media_library_untitledEquipment,
    ),
    MediaGroupKind.diveCenter => mediaNamedGroupLabel(
      e.attachedDiveCenterName,
      l10n.media_library_diveCenterHeader,
      l10n.media_library_untitledDiveCenter,
    ),
    null => l10n.media_library_unlinkedHeader,
  };
}
