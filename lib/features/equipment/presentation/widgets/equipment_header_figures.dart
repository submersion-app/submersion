import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_dive_hours.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owned_for.dart';
import 'package:submersion/features/trips/presentation/navigation/open_trip_list.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a count shows while it is being read.
const _loading = '...';

/// How much a gear item has been used, in its header (issue #6209): its
/// dives and trips, each opening the list it counts (issue #4016), the time
/// of those dives (issue #3550) and how long the item has been owned.
///
/// A fill card is on no dive's gear list (issue #6093) and has no dive
/// figures. Dive time waits for a time to show: no dives, dives with no
/// recorded length, a failed read or a read in flight draw no tile, which
/// would otherwise flash one that may never fill in. With nothing to show
/// the widget takes no room, [padding] included.
class EquipmentHeaderFigures extends ConsumerWidget {
  const EquipmentHeaderFigures({
    super.key,
    required this.equipment,
    this.padding = EdgeInsets.zero,
    this.frame,
  });

  final EquipmentItem equipment;

  /// Around the tiles, when there are any.
  final EdgeInsetsGeometry padding;

  /// Wraps the tiles, when there are any: the page's fade for what it
  /// calculates, whose word would otherwise sit on an empty block.
  final Widget Function(Widget child)? frame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final id = equipment.id;
    final tiles = [
      if (!equipment.isFillCard) ...[
        ?_countTile(
          key: const ValueKey('equipment-figure-dives'),
          read: ref.watch(equipmentDiveCountProvider(id)),
          label: l10n.equipment_detail_divesLabel,
          semanticsLabel: l10n.equipment_detail_divesSemanticLabel,
          inWords: (count) => count == 1
              ? l10n.equipment_detail_divesCountSingular(count)
              : l10n.equipment_detail_divesCountPlural(count),
          open: () => openDiveList(context, ref, DiveFilterState.itemUse(id)),
        ),
        ?_diveTimeTile(context, ref),
        // The count follows the trip filter, so every dive write reloads
        // it: the tile keeps its figure meanwhile.
        ?_countTile(
          key: const ValueKey('equipment-figure-trips'),
          read: ref.watch(equipmentTripCountProvider(id)),
          keepsThroughReload: true,
          label: l10n.equipment_detail_tripsLabel,
          semanticsLabel: l10n.equipment_detail_tripsSemanticLabel,
          inWords: (count) => count == 1
              ? l10n.equipment_detail_tripsCountSingular(count)
              : l10n.equipment_detail_tripsCountPlural(count),
          open: () =>
              openTripList(context, ref, TripFilterState(equipmentId: id)),
        ),
      ],
      // Null for gear the diver does not own (#3326) and without a purchase
      // date.
      if (equipment.ownershipDuration case final owned?)
        _FigureTile(
          key: const ValueKey('equipment-figure-ownedFor'),
          label: l10n.equipment_detail_ownedForLabel,
          value: equipmentOwnedForText(l10n, owned),
        ),
    ];

    if (tiles.isEmpty) return const SizedBox.shrink();
    final wrap = Wrap(
      spacing: Spacing.s24,
      runSpacing: Spacing.s8,
      children: tiles,
    );
    return Padding(padding: padding, child: frame?.call(wrap) ?? wrap);
  }

  /// A count that opens the list it counts when it is above zero, under
  /// the rules of the row it replaced: dots while it is being read, and no
  /// tile once a read has failed, so a number that may be out of date is
  /// neither shown nor offered as a link. With [keepsThroughReload] a
  /// reload still under way leaves the last number up.
  Widget? _countTile({
    required Key key,
    required AsyncValue<int> read,
    required String label,
    required String semanticsLabel,
    required String Function(int count) inWords,
    required VoidCallback open,
    bool keepsThroughReload = false,
  }) {
    _FigureTile tile(int? count) => _FigureTile(
      key: key,
      label: label,
      value: count == null ? _loading : _count(count),
      semanticsLabel: semanticsLabel,
      semanticsValue: count == null ? null : inWords(count),
      onTap: count == null || count <= 0 ? null : open,
    );
    return read.when<Widget?>(
      skipLoadingOnReload: keepsThroughReload,
      data: tile,
      loading: () => tile(null),
      error: (_, _) => null,
    );
  }

  /// The time of the dives the Dives tile counts, once there is any.
  Widget? _diveTimeTile(BuildContext context, WidgetRef ref) {
    final seconds = ref
        .watch(equipmentDiveTimeProvider(equipment.id))
        .maybeWhen(data: (value) => value, orElse: () => 0);
    if (seconds <= 0) return null;
    return _FigureTile(
      key: const ValueKey('equipment-figure-diveTime'),
      label: context.l10n.equipment_detail_diveTimeLabel,
      // Grouped as the count beside it and the Exposure card's hours are.
      value: equipmentDiveHoursText(context.l10n, seconds),
    );
  }

  /// A count with the locale's grouping: 15,000 dives.
  static String _count(int count) => localeNumberFormat().format(count);
}

/// One figure: its value over its label. With [onTap] it is a button that
/// opens what it counts.
class _FigureTile extends StatelessWidget {
  const _FigureTile({
    super.key,
    required this.label,
    required this.value,
    this.semanticsLabel,
    this.semanticsValue,
    this.onTap,
  });

  final String label;
  final String value;

  /// What a tappable tile says it opens, and the count in words.
  final String? semanticsLabel;
  final String? semanticsValue;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onTap = this.onTap;
    final valueStyle = theme.textTheme.titleMedium?.copyWith(
      color: onTap == null ? null : colors.primary,
    );

    // One height for every tile, a button's: a figure that opens a list
    // and one that does not sit on the same lines. A button is as wide as a
    // finger too, however short its number.
    final body = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: Spacing.s48,
        minWidth: onTap == null ? 0 : Spacing.s48,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(value, style: valueStyle)),
              if (onTap != null) ...[
                const SizedBox(width: Spacing.s4),
                Icon(
                  // Onward, whichever way the text runs.
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left
                      : Icons.chevron_right,
                  size: 18,
                  color: colors.primary,
                ),
              ],
            ],
          ),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    // One node either way: a value is read with its label.
    if (onTap == null) return MergeSemantics(child: body);
    // One node: the ink well's tap, under the label and count in words.
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.r8),
        child: Semantics(
          button: true,
          label: semanticsLabel,
          value: semanticsValue,
          child: ExcludeSemantics(child: body),
        ),
      ),
    );
  }
}
