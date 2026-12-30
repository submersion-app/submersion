import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_seller_field.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_money_row.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Notes the sale price leaves for the card's check: unreadable text in it,
/// which a Save must not take as no price.
const String _salePriceUnreadableKey = 'equipment.salePriceUnreadable';

/// Whether the sale can be saved: its price is readable, or it does not show.
bool gearSaleValid(EditSession<EquipmentItem> session) =>
    session.recall<bool>(_salePriceUnreadableKey) != true ||
    session.valueOf(gearStatusField) != EquipmentStatus.sold;

/// What the item sold for and who bought it (issue #6254), under the status
/// and its date. Nothing for gear that is not Sold: the values stay in the
/// sitting, so changing the status back shows them again, and a save drops
/// them.
class GearSaleFields extends ConsumerWidget {
  const GearSaleFields({super.key, required this.session});

  final EditSession<EquipmentItem> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (session.valueOf(gearStatusField) != EquipmentStatus.sold) {
      return const SizedBox.shrink();
    }
    final sale = session.valueOf(gearSalePriceField);
    final paid = session.valueOf(gearPriceField);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GearMoneyRow(
            value: (
              price: sale.price,
              // Sold in what it was bought in, unless told otherwise.
              currency:
                  sale.currency ??
                  (paid.price != null && paid.currency.isNotEmpty
                      ? paid.currency
                      : normalizeCurrencyCode(
                          ref.watch(defaultCurrencyProvider),
                          fallback: 'USD',
                        )),
            ),
            label: context.l10n.equipment_edit_salePriceLabel,
            priceKey: const ValueKey('gear-edit-sale-price'),
            currencyKey: const ValueKey('gear-edit-sale-currency'),
            allowNegative: false,
            onUnreadable: (bad) =>
                session.remember(_salePriceUnreadableKey, bad),
            onChanged: (v) => session.set(gearSalePriceField, (
              price: v.price,
              currency: v.currency,
            )),
          ),
          const SizedBox(height: Spacing.s16),
          EquipmentSellerField(
            role: GearContactRole.buyer,
            value: session.valueOf(gearBuyerField),
            onChanged: (v) => session.set(gearBuyerField, v),
          ),
        ],
      ),
    );
  }
}
