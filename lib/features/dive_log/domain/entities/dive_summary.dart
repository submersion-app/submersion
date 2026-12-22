import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

/// Lightweight dive entity optimized for list display.
///
/// Contains only the fields needed by DiveListTile, avoiding the overhead
/// of loading full DiveSite, DiveCenter, Trip, tanks, equipment, and profile
/// objects. Used with paginated queries to support 5000+ dives efficiently.
class DiveSummary extends Equatable {
  final String id;
  final int? diveNumber;
  final String? name;
  final DateTime dateTime;
  final DateTime? entryTime;
  final double? maxDepth;
  final Duration? bottomTime;

  /// What the dive measured ([Dive.measuredRuntime]), not the stored column:
  /// null for a dive with only a bottom time.
  final Duration? runtime;
  final double? waterTemp;
  final int? rating;
  final bool isFavorite;

  /// Excluded from every descriptive statistic (#526). Surfaced in the
  /// dive list so the diver can see which dives are not being counted.
  final bool excludedFromStats;

  /// Excluded from SAC/RMV and gas-mix aggregates only (#1272).
  final bool excludedFromGasStats;

  /// A planned dive awaiting its dive computer data (issue #2002). Shown
  /// with a marker in the list and never numbered until promoted.
  final bool isPlanned;

  /// A dive marked at the site that waits for its dive computer readings
  /// (issue #637). Shown with a marker in the list and never numbered
  /// until it is filled.
  final bool isDraft;

  /// A draft whose diver has not tapped "Surfaced" yet: no exit time.
  final bool isOpenDraft;
  final DiveMode diveMode;
  final List<String> diveTypeIds;
  final List<Tag> tags;

  // Site fields (from LEFT JOIN, avoids loading full DiveSite object)
  final String? siteName;
  final String? siteCountry;

  /// The site's stored ISO country code (issue #4426).
  final String? siteCountryCode;
  final String? siteRegion;

  /// The site's town and island, the locality [siteLocation] leads with
  /// (issue #5277).
  final String? siteCity;
  final String? siteIsland;
  final double? siteLatitude;
  final double? siteLongitude;

  // Trip fields (from LEFT JOIN trips). Four scalars, deliberately not a Trip
  // object: a list row must never drag a full entity behind it.
  final String? tripId;
  final String? tripName;
  final DateTime? tripStartDate;
  final DateTime? tripEndDate;

  // Cursor field for pagination: COALESCE(entry_time, dive_date_time)
  final int sortTimestamp;

  /// Count of non-dismissed safety review findings (drives the quiet
  /// list badge). Zero when unanalyzed or clean.
  final int safetyFindingCount;

  const DiveSummary({
    required this.id,
    this.diveNumber,
    this.name,
    required this.dateTime,
    this.entryTime,
    this.maxDepth,
    this.bottomTime,
    this.runtime,
    this.waterTemp,
    this.rating,
    this.isFavorite = false,
    this.excludedFromStats = false,
    this.excludedFromGasStats = false,
    this.isPlanned = false,
    this.isDraft = false,
    this.isOpenDraft = false,
    this.diveMode = DiveMode.oc,
    this.diveTypeIds = const ['recreational'],
    this.tags = const [],
    this.siteName,
    this.siteCountry,
    this.siteCountryCode,
    this.siteRegion,
    this.siteCity,
    this.siteIsland,
    this.siteLatitude,
    this.siteLongitude,
    this.tripId,
    this.tripName,
    this.tripStartDate,
    this.tripEndDate,
    required this.sortTimestamp,
    this.safetyFindingCount = 0,
  });

  /// Creates a DiveSummary from a full Dive entity.
  ///
  /// Used for optimistic UI updates — when a mutation returns a full Dive,
  /// we convert it to a DiveSummary to update the paginated list in-memory
  /// without reloading from the database.
  factory DiveSummary.fromDive(Dive dive) {
    final ts = dive.entryTime ?? dive.dateTime;
    return DiveSummary(
      id: dive.id,
      diveNumber: dive.diveNumber,
      name: dive.name,
      dateTime: dive.dateTime,
      entryTime: dive.entryTime,
      maxDepth: dive.maxDepth,
      bottomTime: dive.bottomTime,
      runtime: dive.measuredRuntime,
      waterTemp: dive.waterTemp,
      rating: dive.rating,
      isFavorite: dive.isFavorite,
      excludedFromStats: dive.excludedFromStats,
      excludedFromGasStats: dive.excludedFromGasStats,
      isPlanned: dive.isPlanned,
      isDraft: dive.isDraft,
      isOpenDraft: dive.isDraft && dive.exitTime == null,
      diveMode: dive.diveMode,
      diveTypeIds: dive.diveTypeIds,
      tags: dive.tags,
      siteName: dive.site?.name,
      siteCountry: dive.site?.country,
      siteCountryCode: dive.site?.countryCode,
      siteRegion: dive.site?.region,
      siteCity: dive.site?.city,
      siteIsland: dive.site?.island,
      siteLatitude: dive.site?.location?.latitude,
      siteLongitude: dive.site?.location?.longitude,
      tripId: dive.tripId ?? dive.trip?.id,
      tripName: dive.trip?.name,
      tripStartDate: dive.trip?.startDate,
      tripEndDate: dive.trip?.endDate,
      sortTimestamp: ts.millisecondsSinceEpoch,
      // Optimistic conversions can't know the count; the next DB read
      // corrects it.
      safetyFindingCount: 0,
    );
  }

  /// User-defined name, normalized for display: trimmed, with empty or
  /// whitespace-only values treated as unset (null). Mirrors
  /// [Dive.effectiveName].
  String? get effectiveName {
    final trimmed = name?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// The site's location as [DiveSite.locationString] formats it
  /// (`locality · region, country`), or null when the site names none.
  String? get siteLocation {
    final formatted = DiveSite.formatLocation(
      city: siteCity,
      island: siteIsland,
      region: siteRegion,
      country: siteCountry,
    );
    return formatted.isEmpty ? null : formatted;
  }

  /// Representative (first) dive type slug. Always present (>= 1 invariant).
  String get diveTypeId =>
      diveTypeIds.isEmpty ? 'recreational' : diveTypeIds.first;

  DiveSummary copyWith({
    String? id,
    int? diveNumber,
    String? name,
    DateTime? dateTime,
    DateTime? entryTime,
    double? maxDepth,
    Duration? bottomTime,
    Duration? runtime,
    double? waterTemp,
    int? rating,
    bool? isFavorite,
    bool? excludedFromStats,
    bool? excludedFromGasStats,
    bool? isPlanned,
    bool? isDraft,
    bool? isOpenDraft,
    DiveMode? diveMode,
    List<String>? diveTypeIds,
    List<Tag>? tags,
    String? siteName,
    String? siteCountry,
    String? siteCountryCode,
    String? siteRegion,
    String? siteCity,
    String? siteIsland,
    double? siteLatitude,
    double? siteLongitude,
    String? tripId,
    String? tripName,
    DateTime? tripStartDate,
    DateTime? tripEndDate,
    int? sortTimestamp,
    int? safetyFindingCount,
  }) {
    return DiveSummary(
      id: id ?? this.id,
      diveNumber: diveNumber ?? this.diveNumber,
      name: name ?? this.name,
      dateTime: dateTime ?? this.dateTime,
      entryTime: entryTime ?? this.entryTime,
      maxDepth: maxDepth ?? this.maxDepth,
      bottomTime: bottomTime ?? this.bottomTime,
      runtime: runtime ?? this.runtime,
      waterTemp: waterTemp ?? this.waterTemp,
      rating: rating ?? this.rating,
      isFavorite: isFavorite ?? this.isFavorite,
      excludedFromStats: excludedFromStats ?? this.excludedFromStats,
      excludedFromGasStats: excludedFromGasStats ?? this.excludedFromGasStats,
      isPlanned: isPlanned ?? this.isPlanned,
      isDraft: isDraft ?? this.isDraft,
      isOpenDraft: isOpenDraft ?? this.isOpenDraft,
      diveMode: diveMode ?? this.diveMode,
      diveTypeIds: diveTypeIds ?? this.diveTypeIds,
      tags: tags ?? this.tags,
      siteName: siteName ?? this.siteName,
      siteCountry: siteCountry ?? this.siteCountry,
      siteCountryCode: siteCountryCode ?? this.siteCountryCode,
      siteRegion: siteRegion ?? this.siteRegion,
      siteCity: siteCity ?? this.siteCity,
      siteIsland: siteIsland ?? this.siteIsland,
      siteLatitude: siteLatitude ?? this.siteLatitude,
      siteLongitude: siteLongitude ?? this.siteLongitude,
      tripId: tripId ?? this.tripId,
      tripName: tripName ?? this.tripName,
      tripStartDate: tripStartDate ?? this.tripStartDate,
      tripEndDate: tripEndDate ?? this.tripEndDate,
      sortTimestamp: sortTimestamp ?? this.sortTimestamp,
      safetyFindingCount: safetyFindingCount ?? this.safetyFindingCount,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diveNumber,
    name,
    dateTime,
    entryTime,
    maxDepth,
    bottomTime,
    runtime,
    waterTemp,
    rating,
    isFavorite,
    excludedFromStats,
    excludedFromGasStats,
    isPlanned,
    isDraft,
    isOpenDraft,
    diveMode,
    diveTypeIds,
    tags,
    siteName,
    siteCountry,
    siteCountryCode,
    siteRegion,
    siteCity,
    siteIsland,
    siteLatitude,
    siteLongitude,
    tripId,
    tripName,
    tripStartDate,
    tripEndDate,
    sortTimestamp,
    safetyFindingCount,
  ];
}

/// Cursor for paginated dive queries.
///
/// Uses a triple of (sortTimestamp, diveNumber, id) to uniquely identify
/// the position in the sorted result set. This is more robust than offset-based
/// pagination since it handles insertions/deletions between pages.
class DiveSummaryCursor extends Equatable {
  final int sortTimestamp;
  final int diveNumber;
  final String id;

  const DiveSummaryCursor({
    required this.sortTimestamp,
    required this.diveNumber,
    required this.id,
  });

  @override
  List<Object?> get props => [sortTimestamp, diveNumber, id];
}

/// State for the paginated dive list.
class PaginatedDiveListState extends Equatable {
  final List<DiveSummary> dives;
  final bool isLoadingMore;
  final bool hasMore;
  final DiveSummaryCursor? nextCursor;

  /// Dives the active filter selects, across every page.
  final int totalCount;

  /// Dives the list holds with no filter, for the "34 of 812 dives" title
  /// (#2669). Loaded only when these rows were loaded under an active filter,
  /// and null otherwise, so it also says which of the two the rows are.
  final int? unfilteredTotalCount;

  /// The last attempt to load another page failed.
  ///
  /// Distinguishes "still fetching" from "gave up", so the list can offer a
  /// retry instead of a spinner that will never resolve on its own (#1610).
  final bool loadMoreFailed;

  /// Bumped each time the rows are reloaded from the top, not when a page is appended.
  final int revision;

  const PaginatedDiveListState({
    this.dives = const [],
    this.isLoadingMore = false,
    this.hasMore = true,
    this.nextCursor,
    this.totalCount = 0,
    this.unfilteredTotalCount,
    this.loadMoreFailed = false,
    this.revision = 0,
  });

  PaginatedDiveListState copyWith({
    List<DiveSummary>? dives,
    bool? isLoadingMore,
    bool? hasMore,
    DiveSummaryCursor? nextCursor,
    int? totalCount,
    int? unfilteredTotalCount,
    bool clearNextCursor = false,
    bool? loadMoreFailed,
    int? revision,
  }) {
    return PaginatedDiveListState(
      dives: dives ?? this.dives,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      totalCount: totalCount ?? this.totalCount,
      unfilteredTotalCount: unfilteredTotalCount ?? this.unfilteredTotalCount,
      loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
      revision: revision ?? this.revision,
    );
  }

  @override
  List<Object?> get props => [
    dives,
    isLoadingMore,
    hasMore,
    nextCursor,
    totalCount,
    unfilteredTotalCount,
    loadMoreFailed,
    revision,
  ];
}
