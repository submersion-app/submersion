import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_fill_card_picker.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The fill card a logged cylinder was filled from (issue #6093), opening
/// the card. Nothing for a cylinder without one.
class TankFillCardLine extends ConsumerWidget {
  const TankFillCardLine({super.key, required this.tank});

  final DiveTank tank;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = tank.fillCardId;
    if (id == null) return const SizedBox.shrink();
    final card = ref.watch(fillCardProvider(id)).value?.card;
    if (card == null) return const SizedBox.shrink();
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        key: Key('tank-fill-card-${tank.id}'),
        onTap: () => context.push('/equipment/$id'),
        child: Text(
          fillCardTankLine(context.l10n, card.name, tank.fillCardFills),
        ),
      ),
    );
  }
}

/// What [dive]'s cylinders took from fill cards, as "3 fills · €73.00": one
/// amount per currency, and none for cards with no price per fill. Null when
/// no cylinder names a card, or while its cards load.
String? watchFillsFromCards(WidgetRef ref, AppLocalizations l10n, Dive dive) {
  final ids = {for (final tank in dive.tanks) ?tank.fillCardId};
  if (ids.isEmpty) return null;
  final share = diveFillShare(dive.tanks, {
    for (final id in ids)
      if (ref.watch(fillCardProvider(id)).value case final read?)
        id: read.usage,
  });
  if (share.fills == 0) return null;
  final currencies = share.byCurrency.keys.toList()..sort();
  return [
    l10n.diveLog_fillCard_fillCount(share.fills),
    for (final code in currencies) formatMoney(share.byCurrency[code]!, code),
  ].join(' · ');
}
