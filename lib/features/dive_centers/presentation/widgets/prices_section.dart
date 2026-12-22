import 'package:flutter/material.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_prices_sitting.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/price_edit_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_load_failed.dart';

/// A dive centre's price list (issue #5286): single dives, packages,
/// rentals and fees, each in its own currency, with when the diver last
/// checked them. Matches the page's other sections: a titled column with a
/// 16 px gutter, no card.
///
/// In the page's sitting ([editing]) prices added, edited, reordered and
/// removed are held until Save; [shown] is the sitting a closed card shows.
class PricesSection extends ConsumerWidget {
  const PricesSection({
    super.key,
    required this.center,
    this.editing,
    this.shown,
  });

  /// The centre as shown: its id and its prices-as-of date.
  final DiveCenter center;
  final EditSession<DiveCenter>? editing;
  final EditSession<DiveCenter>? shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sitting = editing ?? shown;
    if (sitting == null) return _build(context, ref, null);
    return ListenableBuilder(
      listenable: sitting,
      builder: (context, _) => _build(context, ref, sitting),
    );
  }

  /// Opens the price sheet for [price], a new one when null, and holds
  /// what it returns in the open card's sitting.
  Future<void> _hold(
    BuildContext context,
    WidgetRef ref,
    DiveCenterPrice? price,
  ) async {
    final session = editing!;
    if (diveCenterPriceList.current(session) == null) {
      await diveCenterPriceList.load(session);
    }
    final before = diveCenterPriceList.current(session);
    if (before == null || session.isDisposed || !context.mounted) return;
    final fallback = ref.read(defaultCurrencyProvider);
    final edit = await showPriceEditSheet(
      context,
      diveCenterId: center.id,
      editing: price,
      // A new price starts in the list's last currency; a stored price with
      // none is in the diver's default, not in the list's last one.
      currency: price == null ? newPriceCurrency(before, fallback) : fallback,
    );
    if (edit == null || session.isDisposed) return;
    final current = diveCenterPriceList.current(session) ?? before;
    diveCenterPriceList.set(session, pricesAfter(current, edit));
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref,
    EditSession<DiveCenter>? sitting,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final fallback = ref.watch(defaultCurrencyProvider);
    final stored =
        ref.watch(diveCenterPricesProvider(center.id)).value ??
        const <DiveCenterPrice>[];
    final prices = sitting == null
        ? stored
        : diveCenterPriceList.current(sitting) ?? stored;
    final loaded = sitting == null
        ? null
        : {
            for (final p in diveCenterPriceList.loaded(sitting) ?? stored)
              p.id: p,
          };
    final asOf = editing == null
        ? center.pricesAsOf
        : editing!.valueOf(diveCenterPricesAsOfField);
    final units = ref.watch(unitFormatterProvider);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget row(DiveCenterPrice price) => _PriceRow(
      key: ValueKey('price-row-${price.id}'),
      price: price,
      fallbackCurrency: fallback,
      changed: loaded != null && loaded[price.id] != price,
      onTap: editing == null ? null : () => _hold(context, ref, price),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.diveCenters_prices_sectionTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (asOf != null && editing == null)
                Padding(
                  padding: const EdgeInsets.only(right: Spacing.s8),
                  child: Text(
                    l10n.diveCenters_prices_asOf(units.formatMonthYear(asOf)),
                    style: muted,
                  ),
                ),
              if (editing == null)
                RecordCardPencil(
                  cardTitle: l10n.diveCenters_prices_sectionTitle,
                )
              else
                IconButton(
                  key: const ValueKey('prices_add'),
                  icon: const Icon(Icons.add),
                  tooltip: l10n.diveCenters_prices_add,
                  onPressed: () => _hold(context, ref, null),
                ),
            ],
          ),
          if (editing case final session?) ...[
            if (diveCenterPriceList.failed(session))
              SittingLoadFailed(
                onRetry: () => diveCenterPriceList.load(session),
              ),
            _AsOfEditor(
              session: session,
              asOf: asOf,
              shown: asOf == null ? null : units.formatDate(asOf),
            ),
          ],
          if (prices.isEmpty)
            Text(
              l10n.diveCenters_prices_empty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else if (editing case final session?)
            ReorderableListView(
              onReorderStart: AppHaptics.of(context).reorderLifted,
              onReorderEnd: AppHaptics.of(context).reorderDropped,

              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: true,
              onReorderItem: (from, to) => diveCenterPriceList.set(
                session,
                pricesReordered(prices, from, to),
              ),
              children: [for (final p in prices) row(p)],
            )
          else
            for (final p in prices) row(p),
        ],
      ),
    );
  }
}

/// The as-of line in the open card: the date, with Checked today and
/// Clear date.
class _AsOfEditor extends StatelessWidget {
  const _AsOfEditor({
    required this.session,
    required this.asOf,
    required this.shown,
  });

  final EditSession<DiveCenter> session;
  final DateTime? asOf;

  /// [asOf] in the diver's date format.
  final String? shown;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final now = clock.now();
    return Wrap(
      spacing: Spacing.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (shown case final date?)
          Text(
            l10n.diveCenters_prices_asOf(date),
            style: theme.textTheme.bodySmall,
          ),
        TextButton(
          key: const ValueKey('prices-checked-today'),
          onPressed: () => session.set(
            diveCenterPricesAsOfField,
            DateTime.utc(now.year, now.month, now.day),
          ),
          child: Text(l10n.diveCenters_prices_checkedToday),
        ),
        if (asOf != null)
          TextButton(
            key: const ValueKey('prices-clear-as-of'),
            onPressed: () => session.set(diveCenterPricesAsOfField, null),
            child: Text(l10n.diveCenters_prices_clearAsOf),
          ),
      ],
    );
  }
}

/// One price: its name on the left, the amount and what it is charged per
/// on the right, and a package's price per dive under its name.
class _PriceRow extends StatelessWidget {
  const _PriceRow({
    super.key,
    required this.price,
    required this.fallbackCurrency,
    required this.changed,
    this.onTap,
  });

  final DiveCenterPrice price;
  final String fallbackCurrency;
  final bool changed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final currency = price.currency ?? fallbackCurrency;
    final perDive = price.kind == PriceKind.divePackage
        ? price.perDiveAmount
        : null;
    final amount = formatMoney(price.amount, currency);
    final trailing = price.unit == PriceUnit.each
        ? amount
        : '$amount ${priceUnitSuffix(l10n, price.unit)}';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.s6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    priceDisplayName(l10n, price),
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (perDive != null)
                    Text(
                      l10n.diveCenters_prices_perDive(
                        formatMoney(perDive, currency),
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (price.notes.isNotEmpty)
                    Text(
                      markdownToPlainText(price.notes),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Spacing.s12),
            Text(
              trailing,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (changed) const RecordChangedDot(),
          ],
        ),
      ),
    );
  }
}
