import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_other_fills.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/fill_card_text.dart';
import 'package:submersion/features/equipment/presentation/widgets/fill_count_stepper.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';

/// How many dives the card lists before the rest fold away: a card of a
/// hundred fills must not push the page's other cards out of reach.
const int _shownDives = 10;

/// What is left of a prepaid fill card (issue #6093), what a fill of it
/// costs and the dives its fills went on. Worked out from the dives each
/// time; only the fills used off the log are entered here.
class FillCardFillsCard extends ConsumerWidget {
  const FillCardFillsCard({super.key, required this.card});

  final EquipmentItem card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final read = ref.watch(fillCardProvider(card.id)).value;
    final onDives = ref.watch(fillCardDivesProvider(card.id)).value;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.equipment_fillCard_sectionTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Divider(),
            if (read != null) _figures(context, ref, read.card, read.usage),
            if (onDives != null) _FillCardDiveList(onDives: onDives),
          ],
        ),
      ),
    );
  }

  Widget _figures(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem card,
    FillCardUsage usage,
  ) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final style = Theme.of(context).textTheme.bodyMedium;
    DetailRow row(String label, String value) =>
        DetailRow.text(label: label, value: value, valueStyle: style);
    return DetailRowGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row(l10n.equipment_fillCard_fillsLeft, fillCardLeftText(l10n, usage)),
          row(l10n.equipment_fillCard_usedOnDives, '${usage.usedOnDives}'),
          DetailRow(
            label: l10n.attrLabel_other_fills_used,
            value: _otherFills(context, ref, usage.otherUsed),
          ),
          if (usage.pricePerFill case final price?)
            row(
              l10n.equipment_fillCard_pricePerFill,
              formatMoney(price, usage.currency),
            ),
          if (card.fillCardExpiresOn case final expires?)
            row(
              l10n.attrLabel_expires_on,
              _expiry(context, expires, units.formatDate),
            ),
        ],
      ),
    );
  }

  /// "12 Mar 2027 · Expires in 77 days", or only the past form once it is.
  String _expiry(
    BuildContext context,
    DateTime expires,
    String Function(DateTime) formatDate,
  ) {
    final l10n = context.l10n;
    final days = daysUntil(expires, DateTime.now());
    if (days < 0) return l10n.equipment_fillCard_expired(formatDate(expires));
    return '${formatDate(expires)} · '
        '${l10n.documents_badge_expiresInDays(days)}';
  }

  /// Changed at once, so it follows the page's lock like any other
  /// whole-record operation: a sitting's unsaved Details would otherwise
  /// write the old count back.
  Widget _otherFills(BuildContext context, WidgetRef ref, int count) {
    if (!offersLogbookChanges) return Text('$count');
    final edit = RecordEditScope.maybeOf<EquipmentItem>(context);
    final reason = recordOperationReason(
      context.l10n,
      recordOperationBlockOf(edit),
    );
    Future<void> change(int next) async {
      final equipment = ref.read(equipmentRepositoryProvider);
      if (edit == null) return setOtherFillsUsed(equipment, card.id, next);
      await recordOperationRunnerOf(edit, record: 'a fill card')(() async {
        await setOtherFillsUsed(equipment, card.id, next);
        return true;
      });
    }

    final stepper = FillCountStepper(
      value: count,
      min: 0,
      onChanged: reason == null ? change : null,
    );
    return reason == null ? stepper : Tooltip(message: reason, child: stepper);
  }
}

/// The dives a card's fills went on, newest first.
class _FillCardDiveList extends ConsumerStatefulWidget {
  const _FillCardDiveList({required this.onDives});

  final FillCardDives onDives;

  @override
  ConsumerState<_FillCardDiveList> createState() => _FillCardDiveListState();
}

class _FillCardDiveListState extends ConsumerState<_FillCardDiveList> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final (:dives, :otherProfileFills) = widget.onDives;
    if (dives.isEmpty && otherProfileFills == 0) {
      return const SizedBox.shrink();
    }
    final shown = _showAll ? dives : dives.take(_shownDives).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Spacing.s8),
        Text(
          l10n.equipment_fillCard_divesTitle,
          style: theme.textTheme.titleSmall,
        ),
        for (final dive in shown)
          InkWell(
            onTap: () => context.push('/dives/${dive.diveId}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.s12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        if (dive.diveNumber case final number?) '#$number',
                        units.formatDate(dive.date),
                        ?dive.siteName,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: Spacing.s8),
                  Text(
                    l10n.diveLog_fillCard_fillCount(dive.fills),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (shown.length < dives.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() => _showAll = true),
              child: Text(l10n.diveLog_edit_suggestions_showAll(dives.length)),
            ),
          ),
        if (otherProfileFills > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Text(
              l10n.equipment_fillCard_otherProfiles(otherProfileFills),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
