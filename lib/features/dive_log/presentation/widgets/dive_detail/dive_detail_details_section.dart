import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_log/presentation/info/dive_details_info.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_fill_card_lines.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/blank_text.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_mode_label.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_course_rows.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_details_derived_rows.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail_row.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/services/rebreather_mount.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_visibility_scale_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/part_of_trip_link.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';

/// The Details card, the same one in the normal section flow and beside
/// Conditions.
class DiveDetailsSection extends ConsumerWidget {
  const DiveDetailsSection({super.key, required this.dive});

  final Dive dive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final title = context.l10n.diveLog_detail_section_details;
    final defaultCurrency = ref.watch(defaultCurrencyProvider);
    final tripCost = _tripCost(ref);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DetailRowGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RecordCardHeader(
                title: title,
                trailing: HeaderInfoButton(
                  title: title,
                  content: (context) {
                    final display = ref.read(gasConsumptionDisplayProvider);
                    return diveDetailsInfo(
                      context.l10n,
                      infoUnits(context),
                      showsSac: display.showsSac,
                      showsRmv: display.showsRmv,
                      // The row shows only with both factors.
                      hasGradientFactors:
                          dive.gradientFactorLow != null &&
                          dive.gradientFactorHigh != null,
                    );
                  },
                ),
              ),
              const Divider(),
              DiveDetailRow(
                label: context.l10n.diveLog_detail_label_diveType,
                value: diveTypeLabels(
                  context.l10n,
                  // The diver's own order (issue #5418), display only.
                  watchDiveTypeIdOrder(ref)(dive.diveTypeIds),
                  typesById: {
                    for (final t
                        in ref.watch(diveTypesProvider).value ??
                            const <DiveTypeEntity>[])
                      t.id: t,
                  },
                ),
              ),
              DiveDetailRow(
                label: context.l10n.diveLog_diveMode_title,
                value: diveModeLabel(context.l10n, dive.diveMode),
              ),
              // How the rebreather was worn, from its item (issue #5785).
              if (_rebreatherMountText(context, dive) case final mount?)
                DiveDetailRow(
                  label: context.l10n.diveLog_detail_label_rebreatherMount,
                  value: mount,
                ),
              if (dive.trip != null) _buildTripRow(context),
              if (dive.trip != null)
                PartOfTripLink(
                  tripId: dive.trip!.id,
                  padding: const EdgeInsets.only(bottom: 8),
                ),
              if (dive.diveCenter != null) _buildDiveCenterRow(context),
              // Free text from the editor or a MacDive/UDDF import (#3229).
              for (final (label, value) in [
                (
                  context.l10n.diveLog_detail_label_diveOperator,
                  dive.diveOperator,
                ),
                (context.l10n.diveLog_detail_label_boatName, dive.boatName),
                (
                  context.l10n.diveLog_detail_label_boatCaptain,
                  dive.boatCaptain,
                ),
              ])
                if (trimmedOrNull(value) case final text?)
                  DiveDetailRow(label: label, value: text),
              // What the dive cost: its share of the trip cost line it is on
              // (issue #5959), else its own cost (issue #5286). A planned
              // line only stands beside it.
              if (tripCost != null && tripCost.setsDiveCost)
                _buildTripCostRow(context, tripCost, defaultCurrency)
              else if (dive.cost case final cost?)
                DiveDetailRow(
                  label: context.l10n.diveLog_detail_label_cost,
                  value: formatMoney(
                    cost,
                    dive.costCurrency ?? defaultCurrency,
                  ),
                ),
              if (tripCost != null && !tripCost.setsDiveCost)
                _buildTripCostRow(context, tripCost, defaultCurrency),
              // Its share of the prepaid cards its cylinders were filled
              // from (issue #6093), beside the cost: gas is only part of it.
              if (watchFillsFromCards(ref, context.l10n, dive)
                  case final fills?)
                DiveDetailRow(
                  label: context.l10n.diveLog_detail_label_fillsFromCards,
                  value: fills,
                ),
              // From the dive as the page holds it, which during a sitting
              // is ahead of what is stored.
              if (dive.courseIds.isNotEmpty)
                DiveCourseRows(diveId: dive.id, courseIds: dive.courseIds),
              if (formatDiveVisibility(
                    meters: dive.visibilityMeters,
                    range: dive.visibilityRange,
                    legacy: dive.visibility,
                    // The trip's scale (issue #5543), else the one for the
                    // dive's water type (issue #5212). Until the trip and
                    // its parent are read, the dive's own trip stands in,
                    // so the band does not flip once they are.
                    scale: effectiveVisibilityScale(
                      diverScales: ref.watch(
                        settingsProvider.select((s) => s.visibilityScales),
                      ),
                      waterType: dive.effectiveWaterType,
                      tripScale: switch (dive.tripId) {
                        final id? => switch (ref.watch(
                          tripScaleResolutionProvider(id),
                        )) {
                          final read when read.hasValue => read.value?.scale,
                          _ => dive.trip?.visibilityScale,
                        },
                        null => null,
                      },
                    ),
                    l10n: context.l10n,
                    units: units,
                  )
                  case final visibility?)
                DiveDetailRow(
                  label: context.l10n.diveLog_detail_label_visibility,
                  value: visibility,
                ),
              if (dive.avgDepth != null)
                DiveDetailRow(
                  label: context.l10n.diveLog_detail_label_avgDepth,
                  value: units.formatDepth(dive.avgDepth),
                ),
              // Effective, so a dive that never had a water type of its own
              // still shows the one its site carries (issue #1427).
              if (dive.effectiveWaterType != null)
                DiveDetailRow(
                  label: context.l10n.diveLog_detail_label_waterType,
                  value: dive.effectiveWaterType!.localizedName(context.l10n),
                ),
              DiveDetailsDerivedRows(dive: dive),
              // An exclusion is set on this card, and would otherwise be
              // nowhere on the page.
              if (diveStatisticsExclusion(context.l10n, dive) case final text?)
                DiveDetailRow(
                  label: context.l10n.diveLog_edit_group_statistics,
                  value: text,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The dive's share of [line], naming it and opening its trip.
  Widget _buildTripCostRow(
    BuildContext context,
    TripCost line,
    String defaultCurrency,
  ) {
    final l10n = context.l10n;
    final share = line.diveShare;
    if (share == null) return const SizedBox.shrink();
    // A node of its own: in the Card it would merge into the card's.
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: () => context.push('/trips/${line.tripId}'),
        child: DiveDetailLinkRow(
          label: line.isPaid
              ? l10n.diveLog_detail_label_cost
              : l10n.diveLog_detail_label_plannedCost,
          title: formatMoney(share, line.currency ?? defaultCurrency),
          subtitle: l10n.diveLog_detail_costFrom(tripCostTitle(l10n, line)),
        ),
      ),
    );
  }

  /// The trip cost line the dive is on (issue #5959), while it can still
  /// count: during a sitting the dive may be held on another trip, and the
  /// line is as stored until Save.
  TripCost? _tripCost(WidgetRef ref) {
    final tripId = dive.tripId;
    if (tripId == null) return null;
    final line = ref.watch(diveTripCostProvider(dive.id)).value;
    if (line == null || line.tripId == tripId) return line;
    final parent = ref.watch(parentTripIdProvider(tripId)).value;
    return line.tripId == parent ? line : null;
  }

  Widget _buildTripRow(BuildContext context) {
    final trip = dive.trip!;
    // A node of its own: in the Card it would merge into the card's.
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.diveLog_detail_semantics_viewTrip(trip.name),
      child: InkWell(
        onTap: () => context.push('/trips/${trip.id}'),
        child: DiveDetailLinkRow(
          label: context.l10n.diveLog_edit_section_trip,
          title: trip.name,
          subtitle: trip.subtitle,
        ),
      ),
    );
  }

  Widget _buildDiveCenterRow(BuildContext context) {
    final logo = dive.diveCenter!.logo;
    // A node of its own: in the Card it would merge into the card's.
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.diveLog_detail_semantics_viewDiveCenter(
        dive.diveCenter!.name,
      ),
      child: InkWell(
        onTap: () => context.push('/dive-centers/${dive.diveCenter!.id}'),
        child: DiveDetailLinkRow(
          label: context.l10n.diveLog_edit_section_diveCenter,
          title: dive.diveCenter!.name,
          // The center's logo when it has one (#4460); the row keeps its
          // plain look otherwise, like the trip row above it.
          leading: logo == null
              ? null
              : DiveCenterAvatar(
                  logo: logo,
                  radius: 10,
                  shape: DiveCenterAvatarShape.roundedSquare,
                  cornerRadius: 4,
                ),
        ),
      ),
    );
  }
}

/// The mounts of the rebreathers [dive] carries, as the catalog labels them
/// and joined with commas, or null when the dive is not a rebreather dive or
/// its rebreather records none (issue #5785). A rebreather dive is the one
/// the cylinder configuration count calls so: a rebreather mode, or a
/// Diluent or Oxygen supply cylinder.
String? _rebreatherMountText(BuildContext context, Dive dive) {
  if (dive.diveMode != DiveMode.ccr &&
      dive.diveMode != DiveMode.scr &&
      !dive.tanks.any((t) => rebreatherRoles.contains(t.role))) {
    return null;
  }
  final mounts = rebreatherMountsOf(dive.gear);
  if (mounts.isEmpty) return null;
  return [
    for (final m in mounts)
      attributeChoiceLabel(
        context.l10n,
        EquipmentAttrKeys.mountConfiguration,
        m,
      ),
  ].join(', ');
}
