import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/equipment/domain/services/gear_bought_from.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_labels_of.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Rows shown before "Show all": a shop can have sold, or bought, a whole
/// kit.
const _collapsedRows = 5;

/// Statuses that mean the item has left the kit, named on its row.
const _leftKit = {
  EquipmentStatus.retired,
  EquipmentStatus.sold,
  EquipmentStatus.lost,
};

/// How the section sits on its page: a card, as the buddy page's sections
/// do, or under a divider with a 16 px gutter, as the dive centre page's do.
enum GearBoughtFromFrame { card, divided }

/// The diver's gear that a buddy ([buddyId]) or a dive centre ([centerId])
/// sold them (issue #5140), under [title]. Builds nothing when there is
/// none, so most buddies and centres show no trace of it. Read-only: the
/// seller is set on the gear item. With [role] buyer, the gear the diver sold
/// to them instead (issue #6254).
class GearBoughtFromSection extends ConsumerStatefulWidget {
  final String? buddyId;
  final String? centerId;
  final String title;
  final GearBoughtFromFrame frame;
  final GearContactRole role;

  const GearBoughtFromSection({
    super.key,
    this.buddyId,
    this.centerId,
    required this.title,
    this.frame = GearBoughtFromFrame.card,
    this.role = GearContactRole.seller,
  });

  @override
  ConsumerState<GearBoughtFromSection> createState() =>
      _GearBoughtFromSectionState();
}

class _GearBoughtFromSectionState extends ConsumerState<GearBoughtFromSection> {
  var _expanded = false;

  bool get _sold => widget.role == GearContactRole.buyer;
  String get _keyPrefix => _sold ? 'gear_sold' : 'gear_bought';

  @override
  Widget build(BuildContext context) {
    final items = (_sold ? gearSoldTo : gearBoughtFrom)(
      ref.watch(allEquipmentProvider).value ?? const [],
      buddyId: widget.buddyId,
      centerId: widget.centerId,
    );
    if (items.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final shown = _expanded ? items : items.take(_collapsedRows).toList();
    final labels = equipmentRowLabelsOf(context, ref, items);
    final theme = Theme.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.title,
          style: widget.frame == GearBoughtFromFrame.card
              ? theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                )
              : theme.textTheme.titleMedium,
        ),
        for (final item in shown) _row(context, item, units, labels[item.id]),
        if (shown.length < items.length)
          TextButton(
            key: ValueKey('${_keyPrefix}_show_all'),
            onPressed: () => setState(() => _expanded = true),
            child: Text(l10n.equipment_boughtFrom_showAll(items.length)),
          ),
      ],
    );
    return switch (widget.frame) {
      GearBoughtFromFrame.card => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Card(
          child: Padding(padding: const EdgeInsets.all(16), child: content),
        ),
      ),
      GearBoughtFromFrame.divided => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: content,
          ),
        ],
      ),
    };
  }

  Widget _row(
    BuildContext context,
    EquipmentItem item,
    UnitFormatter units,
    EquipmentRowLabel? label,
  ) {
    final l10n = context.l10n;
    final date = _sold ? item.ownershipEndDate : item.purchaseDate;
    final details = label?.subtitleParts ?? const <String>[];
    final dated = switch (date) {
      null => null,
      final day when _sold => l10n.equipment_rowLabel_sold(
        units.formatDate(day),
      ),
      final day => l10n.equipment_rowLabel_purchased(units.formatDate(day)),
    };
    final subtitle = [
      ...details,
      // The label already has the date when only it tells two items apart.
      if (dated != null && !details.contains(dated)) dated,
      // The status the diver reads: a legacy row retired by is_active alone
      // still stores Active. Everything under "Sold to" is Sold.
      if (!_sold && _leftKit.contains(item.effectiveStatus))
        item.effectiveStatus.localizedName(l10n),
    ].join(' · ');
    return ListTile(
      key: ValueKey('${_keyPrefix}_${item.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text(item.name),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/equipment/${item.id}'),
    );
  }
}
