import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/presentation/utils/hose_length_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_badge_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/fill_card_text.dart';
import 'package:submersion/features/equipment/presentation/utils/condition_finding_text.dart';
import 'package:submersion/shared/widgets/max_width_fraction.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_tile_location.dart';
import 'package:submersion/features/firmware/presentation/widgets/firmware_update_badge.dart';

/// What an equipment card shows at its line ends (issue #5542), for the
/// detailed and compact cards alike: [type] ends the name line, [badge], the
/// most urgent of the item's signals, the line under it, and [isOverdue] says
/// the badge is an overdue service or a significant finding.
typedef EquipmentEndLabels = ({Widget type, Widget? badge, bool isOverdue});

/// Works out an equipment card's [EquipmentEndLabels] for [item].
///
/// [location] is where the item is kept, shown when no badge needs the
/// slot; [rollupInstalledParts] rolls the parts installed in the item into
/// its badge (the assembly view); [showHoseLength] puts a hose's length in
/// place of its type word (issue #2149).
EquipmentEndLabels equipmentEndLabels(
  BuildContext context,
  WidgetRef ref, {
  required EquipmentItem item,
  EquipmentLocation? location,
  bool rollupInstalledParts = false,
  bool showHoseLength = false,
}) {
  final theme = Theme.of(context);
  // Watched only under the hose length sort, so the other sorts never
  // rebuild on a unit change they do not show.
  final hoseLength = showHoseLength
      ? hoseLengthLabel(item, ref.watch(unitFormatterProvider), context.l10n)
      : null;
  // The rollup (issue #1487): a due part lights its assembly, and the
  // badge names the part. An ok rollup is no badge, as before.
  // Gear the diver does not own (#3326) is not theirs to look after, so
  // nothing outranks its status in the slot, not even a finding left from
  // when the item was thought owned. A fill card (#6093) is no gear to look
  // after either, whatever is left from before it was made one.
  final maintained = !item.isRental && !item.isFillCard;
  final rollup = !maintained
      ? null
      : ref
            .watch(
              rollupInstalledParts
                  ? equipmentAssemblyRollupClockProvider
                  : equipmentRollupClockProvider,
            )
            .value?[item.id];
  final dueClock =
      rollup == null || rollup.status.severity == ServiceClockSeverity.ok
      ? null
      : rollup;
  // A condition finding competes with the clock for the one badge slot
  // (condition phase 4b); a significant finding lights the avatar too.
  final shownFinding = !maintained
      ? null
      : ref.watch(conditionBadgeProvider).value?[item.id];
  final source = pickBadgeSource(
    clockSeverity: dueClock?.status.severity,
    finding: shownFinding,
  );
  final isOverdue = source == BadgeSource.finding
      ? shownFinding!.severity == ConditionSeverity.significant
      : dueClock?.status.severity == ServiceClockSeverity.overdue;
  final worstClock = source == BadgeSource.finding ? null : dueClock;
  final finding = source == BadgeSource.finding ? shownFinding : null;
  final firmwareUpdate = maintained && hasFirmwareUpdate(ref, item.id);

  // Every label here is one line: each is width-capped at the end of its
  // line, so a wrapped label would push the card taller than its text.
  final typeLabel = Text(
    hoseLength ?? item.type.localizedName(context.l10n),
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );

  // One second line at most, most urgent first. The place takes it only
  // when no badge needs it (issue #3625): a badge asks for action, and the
  // place is on the detail page.
  final place = location;
  // A fill card's count or expiry (issue #6093) is what its line is for, so
  // it goes before the place it is kept.
  final fillUsage = item.isFillCard
      ? (ref.watch(fillCardUsagesProvider).value ?? const {})[item.id]
      : null;
  final fillState = fillUsage == null
      ? null
      : fillCardStateText(
          context.l10n,
          item,
          fillUsage,
          today: DateTime.now(),
          formatDate: ref.watch(unitFormatterProvider).formatDate,
        );
  final Widget? secondLine;
  if (finding != null) {
    final significant = finding.severity == ConditionSeverity.significant;
    secondLine = Text(
      conditionFindingShortLabel(finding.rule, context.l10n),
      style: theme.textTheme.labelSmall?.copyWith(
        color: significant
            ? theme.colorScheme.error
            : theme.colorScheme.tertiary,
        fontWeight: FontWeight.w600,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  } else if (worstClock != null) {
    secondLine = ServiceStatusIndicator(clock: worstClock, subjectId: item.id);
  } else if (firmwareUpdate) {
    // A newer firmware release (issue #5104), below a clock or finding.
    secondLine = const FirmwareUpdateBadge();
  } else if (item.status != EquipmentStatus.active) {
    // A retired card still says it is used up, or what was left on it. One
    // only wished for has nothing to count.
    secondLine = Text(
      [
        item.status.localizedName(context.l10n),
        if (item.status != EquipmentStatus.wanted) ?fillState,
      ].join(' · '),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSecondaryContainer,
        fontWeight: FontWeight.w500,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  } else if (fillState != null) {
    secondLine = Text(
      fillState,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  } else if (place != null) {
    secondLine = EquipmentTileLocation(location: place);
  } else {
    secondLine = null;
  }

  return (type: typeLabel, badge: secondLine, isOverdue: isOverdue);
}

/// The share of its second line an item's badge may take: a fill card's
/// count or expiry (issue #6093) is what that line is for, and a third of a
/// phone cuts "Expires in 12 days" short.
double equipmentBadgeFraction(EquipmentItem item) =>
    item.isFillCard ? 2 / 3 : kListTileTrailingMaxWidthFraction;

/// One line of an equipment card: [lead] takes the room, and [end], when
/// there is one, sits at the line's end, capped at a share of it (issue
/// #1981).
class EquipmentEndAlignedLine extends StatelessWidget {
  const EquipmentEndAlignedLine({
    super.key,
    required this.lead,
    this.end,
    this.endFraction = kListTileTrailingMaxWidthFraction,
  });

  final Widget lead;
  final Widget? end;

  /// The share of the line [end] may take.
  final double endFraction;

  @override
  Widget build(BuildContext context) {
    final end = this.end;
    if (end == null) return lead;
    // A Row offers its end child unbounded width, so the line's own width
    // is handed down first for the fraction to cap against.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(child: lead),
          const SizedBox(width: Spacing.s8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: MaxWidthFraction(fraction: endFraction, child: end),
          ),
        ],
      ),
    );
  }
}
