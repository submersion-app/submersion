import 'package:submersion/core/constants/enums.dart';
import 'package:flutter/foundation.dart' show listEquals;

import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';

/// Filter state for the dive list.
///
/// A plain model the filter sheet edits. It evaluates nothing itself: every
/// consumer (the paginated list and its count, Statistics, the table, map
/// and export views) lowers it through `DiveFilterQuery.toQuery()` and
/// compiles that one tree to SQL (#2365).
class DiveFilterState {
  /// Inclusive first day of the range, treated as a CALENDAR DATE: only the
  /// year/month/day are read, and any time-of-day or timezone flag the value
  /// carries is discarded.
  ///
  /// Producers build these locally (the filter sheet's presets, and
  /// `showAppDatePicker` by construction) while `dives.dive_date_time` holds a
  /// wall clock flagged as UTC. Comparing the two frames raw shifted the day
  /// boundary by the device's UTC offset (issue #1368), so every comparison
  /// site goes through [startDateBoundMs] / [endDateBoundMs] instead.
  final DateTime? startDate;

  /// Inclusive last day of the range. See [startDate] for the calendar-date
  /// semantics; the whole of this day is kept.
  final DateTime? endDate;
  final String? diveTypeId;
  final String? siteId;
  final String? tripId;
  final String? diveCenterId;
  final double? minDepth;
  final double? maxDepth;

  /// Inclusive altitude bounds in metres (#5783), matched against the
  /// dive's own altitude, else its site's (the registry's `altitude`).
  final double? minAltitude;
  final double? maxAltitude;
  final bool? favoritesOnly;

  /// When true, keep only dives the diver excluded from statistics, so
  /// they can find and review them (#526). Null means this axis is off.
  ///
  /// This is a view filter for *finding* excluded dives. It plays no part
  /// in enforcing the exclusion; that is DiveStatsScope's job and applies
  /// unconditionally, whether or not this axis is set.
  final bool? excludedFromStatsOnly;

  /// Decompression status, resolved as the Insights deco card resolves it:
  /// the recorded profile signal (a deco-stop profile point, a
  /// `decoStopStart` event, or a positive ceiling on a profile carrying no
  /// deco-type data at all), else the app's own analysis of the profile
  /// (#4461). Null means no filter; true/false restrict to deco/no-deco
  /// dives. Dives with neither (no profile, or not yet analyzed) match
  /// neither.
  ///
  /// Lowered to the registry's `deco` field, whose SQL is
  /// `decoSignalCondition`, so every path evaluates it the same way.
  final bool? decoOnly;

  /// True to restrict the list to dives with no buddy assigned: neither the
  /// legacy free-text `buddy` field nor a linked buddy is set.
  final bool? noBuddyOnly;

  /// True to restrict the list to dives where the diver's own role is not
  /// set (#3622). Lowered to the registry's `role` field, empty. Since
  /// #4409 a choice within the [diverRoleIds] axis (Not set), so it ORs
  /// with any roles listed there.
  final bool? noRoleOnly;

  /// The diver's own roles to keep (OR within the axis, #4409), matched on
  /// every role a dive holds through the `myRole` relation.
  final List<String> diverRoleIds;

  /// True to restrict the list to dives with no known entry method: none on
  /// the dive, and none its site can stand in for (#3806). The dives the
  /// entry method chart counts as Not recorded.
  final bool? noEntryMethodOnly;
  final List<String> tagIds;

  /// Restricts results to dives whose [Dive.dateTime] falls on one of these
  /// weekdays, using [DateTime.weekday] numbering (1 = Monday, 7 = Sunday).
  /// ANDs with [startDate]/[endDate] when both are set, like every other
  /// axis in this filter.
  final List<int> weekdays;

  // v1.5: Additional filter criteria
  final List<String> equipmentIds;

  /// With [equipmentIds], keep only the dives they were used on: a plan has
  /// not used them (issue #3932). The item page's links set it, through
  /// [DiveFilterState.itemUse], so the list shows what their counts read. The
  /// diver's own equipment filter leaves it off, because it finds plans too.
  /// It narrows [equipmentIds], so it is no axis of its own, and it ends with
  /// them: changing the items drops it.
  final bool equipmentUsedOnly;
  final String? buddyNameFilter;

  /// Linked buddy to restrict to: a live check against the `dive_buddies`
  /// junction, never the legacy free-text `buddy` column. The buddy page's
  /// "View all" sets it beside [diveIds], so a dive that loses its link
  /// while the filter is active drops out (issue #1919).
  final String? buddyId;
  final List<String> diveIds;

  /// What [diveIds] are, for their chip ("Cloud cover: Clear") when a chart
  /// opened them (#3805). Filters nothing, so it is no axis of its own.
  final String? diveIdsLabel;

  /// The dives whose gas class, from their bottom gas, is this one (issue
  /// #5510): the Refine sheet's gas chips. Replaces the O2 range those chips
  /// set, which also matched a stage or deco bottle.
  final DiveGasClass? gasClass;
  final int? minRating;
  final int? minBottomTimeMinutes;
  final int? maxBottomTimeMinutes;

  /// Registered dive computer to restrict the list to, matched on
  /// `dives.computer_id`.
  ///
  /// Keyed on the computer id rather than its serial number: firmware often
  /// reports no serial, which used to leave those computers unfilterable
  /// (issue #1064).
  final String? computerId;
  final String? customFieldKey;
  final String? customFieldValue;

  /// Equipment-attribute conditions (curated keys only, issue #1805),
  /// combined with AND. A dive satisfies one when any item linked to it
  /// matches, directly or through a cylinder the transmitter registry
  /// matched. Suit thickness is one of them
  /// ([EquipmentAttrCondition.suitThickness]).
  final List<EquipmentAttrCondition> equipmentAttrConditions;

  /// Water temperature bounds in celsius against `dives.water_temp`. A dive
  /// with no recorded temperature never matches a set bound.
  final double? minWaterTemp;
  final double? maxWaterTemp;

  /// Visibility bounds in metres against `dives.visibility_meters`, or for a
  /// band-picked dive its whole range (issue #3226); the legacy `visibility`
  /// bucket column is read-only and ignored.
  final double? minVisibility;
  final double? maxVisibility;

  /// Water types to keep (OR within the axis), matched on the dive's
  /// effective water type: its own, else its site's.
  final List<WaterType> waterTypes;

  /// True to also keep dives with no effective water type (#3806), the dives
  /// the water type chart counts as Not recorded. A choice within the
  /// [waterTypes] axis, so it ORs with any types listed there.
  final bool? noWaterType;

  /// Base tank configurations to keep (OR within the axis), as the Tank
  /// configuration card sorts dives (#3804).
  final List<TankBaseConfiguration> tankConfigurations;

  /// Tank extras to keep (OR within the axis). A dive can have several, so
  /// this ANDs with [tankConfigurations] like any other pair of axes.
  final List<TankConfigurationExtra> tankExtras;

  /// Species ids: keep dives with a sighting of ANY listed species.
  final List<String> speciesIds;

  /// Site ids (OR within the axis), the set form of [siteId]; both apply when
  /// both are set. Explore lowers a place mention ("Bonaire") to this.
  final List<String> siteIds;

  /// The advanced part of the filter: a query tree the typed field or the
  /// rule builder edits (#2365). ANDed with every other axis by
  /// `toQuery()`. Null means no advanced conditions.
  final QueryNode? query;

  /// "All dives" in the search row (#2773): while true every axis other
  /// than [query] is kept but not applied, so the typed search runs over
  /// the whole log. Only the dive list's search row sets it; Open in
  /// Insights hands over [effective] instead, since Insights has no toggle.
  final bool axesSuspended;

  const DiveFilterState({
    this.startDate,
    this.endDate,
    this.diveTypeId,
    this.siteId,
    this.tripId,
    this.diveCenterId,
    this.minDepth,
    this.maxDepth,
    this.minAltitude,
    this.maxAltitude,
    this.favoritesOnly,
    this.excludedFromStatsOnly,
    this.decoOnly,
    this.noBuddyOnly,
    this.noRoleOnly,
    this.diverRoleIds = const [],
    this.noEntryMethodOnly,
    this.tagIds = const [],
    this.weekdays = const [],
    this.equipmentIds = const [],
    this.equipmentUsedOnly = false,
    this.buddyNameFilter,
    this.buddyId,
    this.diveIds = const [],
    this.diveIdsLabel,
    this.gasClass,
    this.minRating,
    this.minBottomTimeMinutes,
    this.maxBottomTimeMinutes,
    this.computerId,
    this.customFieldKey,
    this.customFieldValue,
    this.equipmentAttrConditions = const [],
    this.minWaterTemp,
    this.maxWaterTemp,
    this.minVisibility,
    this.maxVisibility,
    this.waterTypes = const [],
    this.noWaterType,
    this.tankConfigurations = const [],
    this.tankExtras = const [],
    this.speciesIds = const [],
    this.siteIds = const [],
    this.query,
    this.axesSuspended = false,
  });

  /// The dives item [equipmentId] was used on, as its page counts them.
  factory DiveFilterState.itemUse(String equipmentId) =>
      DiveFilterState(equipmentIds: [equipmentId], equipmentUsedOnly: true);

  /// Inclusive lower bound for `dives.dive_date_time`, in the wall-clock-as-UTC
  /// epoch milliseconds that column stores. Null when [startDate] is unset.
  ///
  /// Every date comparison, in SQL and in [apply], binds this value, so the
  /// three implementations of the axis cannot drift apart.
  int? get startDateBoundMs {
    final date = startDate;
    if (date == null) return null;
    return wallClockUtcDayStart(date).millisecondsSinceEpoch;
  }

  /// EXCLUSIVE upper bound for `dives.dive_date_time`: the start of the day
  /// after [endDate], so the whole of the end day is inside the range. Null
  /// when [endDate] is unset.
  int? get endDateBoundMs {
    final date = endDate;
    if (date == null) return null;
    // UTC has no DST, so adding a day here is exact.
    return wallClockUtcDayStart(
      date,
    ).add(const Duration(days: 1)).millisecondsSinceEpoch;
  }

  bool get hasActiveFilters => activeAxisCount > 0;

  /// How many independent axes are active; a range (dates, depth, O2,
  /// bottom time) counts once. The single list of axes: [hasActiveFilters]
  /// is derived from it, so a new axis cannot be counted by one and missed
  /// by the other.
  int get activeAxisCount => [
    startDate != null || endDate != null,
    diveTypeId != null,
    siteId != null,
    tripId != null,
    diveCenterId != null,
    minDepth != null || maxDepth != null,
    minAltitude != null || maxAltitude != null,
    favoritesOnly == true,
    excludedFromStatsOnly == true,
    decoOnly != null,
    noBuddyOnly == true,
    diverRoleIds.isNotEmpty || noRoleOnly == true,
    noEntryMethodOnly == true,
    tagIds.isNotEmpty,
    weekdays.isNotEmpty,
    equipmentIds.isNotEmpty,
    buddyNameFilter != null && buddyNameFilter!.isNotEmpty,
    buddyId != null,
    diveIds.isNotEmpty,
    gasClass != null,
    minRating != null,
    minBottomTimeMinutes != null || maxBottomTimeMinutes != null,
    computerId != null,
    customFieldKey != null && customFieldKey!.isNotEmpty,
    equipmentAttrConditions.isNotEmpty,
    // Explore's axes (#2195); a bound pair counts once, like depth.
    minWaterTemp != null || maxWaterTemp != null,
    minVisibility != null || maxVisibility != null,
    waterTypes.isNotEmpty || noWaterType == true,
    tankConfigurations.isNotEmpty,
    tankExtras.isNotEmpty,
    speciesIds.isNotEmpty,
    siteIds.isNotEmpty,
    query != null,
  ].where((active) => active).length;

  /// Active axes the Refine panel owns: everything but the typed [query].
  int get panelAxisCount => activeAxisCount - (query != null ? 1 : 0);

  /// What actually applies: the query alone while [axesSuspended].
  DiveFilterState get effective =>
      axesSuspended ? DiveFilterState(query: query) : this;

  /// Value equality over every axis, so an unchanged filter set again is
  /// no change to a listener, and the id-set family keyed on the filter
  /// reuses its instance for an equal filter.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiveFilterState &&
          other.startDate == startDate &&
          other.endDate == endDate &&
          other.diveTypeId == diveTypeId &&
          other.siteId == siteId &&
          other.tripId == tripId &&
          other.diveCenterId == diveCenterId &&
          other.minDepth == minDepth &&
          other.maxDepth == maxDepth &&
          other.minAltitude == minAltitude &&
          other.maxAltitude == maxAltitude &&
          other.favoritesOnly == favoritesOnly &&
          other.excludedFromStatsOnly == excludedFromStatsOnly &&
          other.decoOnly == decoOnly &&
          other.noBuddyOnly == noBuddyOnly &&
          other.noRoleOnly == noRoleOnly &&
          listEquals(other.diverRoleIds, diverRoleIds) &&
          other.noEntryMethodOnly == noEntryMethodOnly &&
          listEquals(other.tagIds, tagIds) &&
          listEquals(other.weekdays, weekdays) &&
          listEquals(other.equipmentIds, equipmentIds) &&
          other.equipmentUsedOnly == equipmentUsedOnly &&
          other.buddyNameFilter == buddyNameFilter &&
          other.buddyId == buddyId &&
          listEquals(other.diveIds, diveIds) &&
          other.diveIdsLabel == diveIdsLabel &&
          other.gasClass == gasClass &&
          other.minRating == minRating &&
          other.minBottomTimeMinutes == minBottomTimeMinutes &&
          other.maxBottomTimeMinutes == maxBottomTimeMinutes &&
          other.computerId == computerId &&
          other.customFieldKey == customFieldKey &&
          other.customFieldValue == customFieldValue &&
          listEquals(other.equipmentAttrConditions, equipmentAttrConditions) &&
          other.minWaterTemp == minWaterTemp &&
          other.maxWaterTemp == maxWaterTemp &&
          other.minVisibility == minVisibility &&
          other.maxVisibility == maxVisibility &&
          listEquals(other.waterTypes, waterTypes) &&
          other.noWaterType == noWaterType &&
          listEquals(other.tankConfigurations, tankConfigurations) &&
          listEquals(other.tankExtras, tankExtras) &&
          listEquals(other.speciesIds, speciesIds) &&
          listEquals(other.siteIds, siteIds) &&
          other.query == query &&
          other.axesSuspended == axesSuspended;

  @override
  int get hashCode => Object.hashAll([
    startDate,
    endDate,
    diveTypeId,
    siteId,
    tripId,
    diveCenterId,
    minDepth,
    maxDepth,
    minAltitude,
    maxAltitude,
    favoritesOnly,
    excludedFromStatsOnly,
    decoOnly,
    noBuddyOnly,
    noRoleOnly,
    Object.hashAll(diverRoleIds),
    noEntryMethodOnly,
    Object.hashAll(tagIds),
    Object.hashAll(weekdays),
    Object.hashAll(equipmentIds),
    equipmentUsedOnly,
    buddyNameFilter,
    buddyId,
    Object.hashAll(diveIds),
    diveIdsLabel,
    gasClass,
    minRating,
    minBottomTimeMinutes,
    maxBottomTimeMinutes,
    computerId,
    customFieldKey,
    customFieldValue,
    Object.hashAll(equipmentAttrConditions),
    minWaterTemp,
    maxWaterTemp,
    minVisibility,
    maxVisibility,
    Object.hashAll(waterTypes),
    noWaterType,
    Object.hashAll(tankConfigurations),
    Object.hashAll(tankExtras),
    Object.hashAll(speciesIds),
    Object.hashAll(siteIds),
    query,
    axesSuspended,
  ]);

  DiveFilterState copyWith({
    DateTime? startDate,
    DateTime? endDate,
    String? diveTypeId,
    String? siteId,
    String? tripId,
    String? diveCenterId,
    double? minDepth,
    double? maxDepth,
    double? minAltitude,
    double? maxAltitude,
    bool? favoritesOnly,
    bool? excludedFromStatsOnly,
    bool? decoOnly,
    bool? noBuddyOnly,
    bool? noRoleOnly,
    List<String>? diverRoleIds,
    bool? noEntryMethodOnly,
    List<String>? tagIds,
    List<int>? weekdays,
    List<String>? equipmentIds,
    bool? equipmentUsedOnly,
    String? buddyNameFilter,
    String? buddyId,
    List<String>? diveIds,
    String? diveIdsLabel,
    DiveGasClass? gasClass,
    int? minRating,
    int? minBottomTimeMinutes,
    int? maxBottomTimeMinutes,
    String? computerId,
    String? customFieldKey,
    String? customFieldValue,
    List<EquipmentAttrCondition>? equipmentAttrConditions,
    double? minWaterTemp,
    double? maxWaterTemp,
    double? minVisibility,
    double? maxVisibility,
    List<WaterType>? waterTypes,
    bool? noWaterType,
    List<TankBaseConfiguration>? tankConfigurations,
    List<TankConfigurationExtra>? tankExtras,
    List<String>? speciesIds,
    List<String>? siteIds,
    QueryNode? query,
    bool? axesSuspended,
    bool clearStartDate = false,
    bool clearEndDate = false,
    bool clearDiveType = false,
    bool clearSiteId = false,
    bool clearTripId = false,
    bool clearDiveCenterId = false,
    bool clearMinDepth = false,
    bool clearMaxDepth = false,
    bool clearMinAltitude = false,
    bool clearMaxAltitude = false,
    bool clearFavoritesOnly = false,
    bool clearExcludedFromStatsOnly = false,
    bool clearDecoOnly = false,
    bool clearNoBuddyOnly = false,
    bool clearNoRoleOnly = false,
    bool clearDiverRoleIds = false,
    bool clearNoEntryMethodOnly = false,
    bool clearTagIds = false,
    bool clearWeekdays = false,
    bool clearEquipmentIds = false,
    bool clearBuddyNameFilter = false,
    bool clearBuddyId = false,
    bool clearDiveIds = false,
    bool clearGasClass = false,
    bool clearMinRating = false,
    bool clearMinBottomTimeMinutes = false,
    bool clearMaxBottomTimeMinutes = false,
    bool clearComputerId = false,
    bool clearCustomFieldKey = false,
    bool clearCustomFieldValue = false,
    bool clearEquipmentAttrConditions = false,
    bool clearMinWaterTemp = false,
    bool clearMaxWaterTemp = false,
    bool clearMinVisibility = false,
    bool clearMaxVisibility = false,
    bool clearWaterTypes = false,
    bool clearNoWaterType = false,
    bool clearTankConfigurations = false,
    bool clearTankExtras = false,
    bool clearSpeciesIds = false,
    bool clearSiteIds = false,
    bool clearQuery = false,
  }) {
    return DiveFilterState(
      minWaterTemp: clearMinWaterTemp
          ? null
          : (minWaterTemp ?? this.minWaterTemp),
      maxWaterTemp: clearMaxWaterTemp
          ? null
          : (maxWaterTemp ?? this.maxWaterTemp),
      minVisibility: clearMinVisibility
          ? null
          : (minVisibility ?? this.minVisibility),
      maxVisibility: clearMaxVisibility
          ? null
          : (maxVisibility ?? this.maxVisibility),
      waterTypes: clearWaterTypes ? const [] : (waterTypes ?? this.waterTypes),
      noWaterType: clearNoWaterType ? null : (noWaterType ?? this.noWaterType),
      tankConfigurations: clearTankConfigurations
          ? const []
          : (tankConfigurations ?? this.tankConfigurations),
      tankExtras: clearTankExtras ? const [] : (tankExtras ?? this.tankExtras),
      speciesIds: clearSpeciesIds ? const [] : (speciesIds ?? this.speciesIds),
      siteIds: clearSiteIds ? const [] : (siteIds ?? this.siteIds),
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      diveTypeId: clearDiveType ? null : (diveTypeId ?? this.diveTypeId),
      siteId: clearSiteId ? null : (siteId ?? this.siteId),
      tripId: clearTripId ? null : (tripId ?? this.tripId),
      diveCenterId: clearDiveCenterId
          ? null
          : (diveCenterId ?? this.diveCenterId),
      minDepth: clearMinDepth ? null : (minDepth ?? this.minDepth),
      maxDepth: clearMaxDepth ? null : (maxDepth ?? this.maxDepth),
      minAltitude: clearMinAltitude ? null : (minAltitude ?? this.minAltitude),
      maxAltitude: clearMaxAltitude ? null : (maxAltitude ?? this.maxAltitude),
      favoritesOnly: clearFavoritesOnly
          ? null
          : (favoritesOnly ?? this.favoritesOnly),
      excludedFromStatsOnly: clearExcludedFromStatsOnly
          ? null
          : (excludedFromStatsOnly ?? this.excludedFromStatsOnly),
      decoOnly: clearDecoOnly ? null : (decoOnly ?? this.decoOnly),
      noBuddyOnly: clearNoBuddyOnly ? null : (noBuddyOnly ?? this.noBuddyOnly),
      noRoleOnly: clearNoRoleOnly ? null : (noRoleOnly ?? this.noRoleOnly),
      diverRoleIds: clearDiverRoleIds
          ? const []
          : (diverRoleIds ?? this.diverRoleIds),
      noEntryMethodOnly: clearNoEntryMethodOnly
          ? null
          : (noEntryMethodOnly ?? this.noEntryMethodOnly),
      tagIds: clearTagIds ? const [] : (tagIds ?? this.tagIds),
      weekdays: clearWeekdays ? const [] : (weekdays ?? this.weekdays),
      equipmentIds: clearEquipmentIds
          ? const []
          : (equipmentIds ?? this.equipmentIds),
      equipmentUsedOnly:
          equipmentUsedOnly ??
          (!clearEquipmentIds &&
              equipmentIds == null &&
              this.equipmentUsedOnly),
      buddyNameFilter: clearBuddyNameFilter
          ? null
          : (buddyNameFilter ?? this.buddyNameFilter),
      buddyId: clearBuddyId ? null : (buddyId ?? this.buddyId),
      diveIds: clearDiveIds ? const [] : (diveIds ?? this.diveIds),
      diveIdsLabel: clearDiveIds ? null : (diveIdsLabel ?? this.diveIdsLabel),
      gasClass: clearGasClass ? null : (gasClass ?? this.gasClass),
      minRating: clearMinRating ? null : (minRating ?? this.minRating),
      minBottomTimeMinutes: clearMinBottomTimeMinutes
          ? null
          : (minBottomTimeMinutes ?? this.minBottomTimeMinutes),
      maxBottomTimeMinutes: clearMaxBottomTimeMinutes
          ? null
          : (maxBottomTimeMinutes ?? this.maxBottomTimeMinutes),
      computerId: clearComputerId ? null : (computerId ?? this.computerId),
      customFieldKey: clearCustomFieldKey
          ? null
          : (customFieldKey ?? this.customFieldKey),
      customFieldValue: clearCustomFieldValue
          ? null
          : (customFieldValue ?? this.customFieldValue),
      equipmentAttrConditions: clearEquipmentAttrConditions
          ? const []
          : (equipmentAttrConditions ?? this.equipmentAttrConditions),
      query: clearQuery ? null : (query ?? this.query),
      axesSuspended: axesSuspended ?? this.axesSuspended,
    );
  }
}
