import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/utils/fill_card_text.dart';
import 'package:submersion/features/equipment/presentation/widgets/fill_count_stepper.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// [tank] filled from [card], taking the usual number of fills for its role.
DiveTank tankFilledFrom(DiveTank tank, EquipmentItem card) => tank.copyWith(
  fillCardId: card.id,
  fillCardFills: defaultFillsFor(tank.role),
);

/// "Fill card: Trimix card · 2 fills" for a cylinder filled from the card
/// named [card]; a single fill goes without saying.
String fillCardTankLine(AppLocalizations l10n, String card, int? fills) => [
  l10n.diveLog_tank_fillCardLine(card),
  if (fills != null && fills > 1) l10n.diveLog_fillCard_fillCount(fills),
].join(' · ');

/// The width from which the fill count sits beside the card, not under it.
const double _sideBySide = 480;

/// The prepaid fill card a cylinder was filled from (issue #6093) and how
/// many fills it took. Draws nothing while there is no card the cylinder
/// could name, so a diver without one never sees it.
class TankFillCardPicker extends StatelessWidget {
  const TankFillCardPicker({
    super.key,
    required this.tank,
    required this.choices,
    required this.diveDate,
    required this.units,
    required this.onChanged,
  });

  final DiveTank tank;
  final FillCardChoices choices;
  final DateTime diveDate;
  final UnitFormatter units;

  /// The card picked, or null for none, and the fills taken from it.
  final void Function(String? cardId, int? fills) onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cards = fillCardsForTank(tank, choices, diveDate);
    if (cards.isEmpty) return const SizedBox.shrink();
    // A card deleted while the dive is open is no longer listed; the
    // dropdown asserts on a value it has no entry for.
    final linked = cards.any((c) => c.id == tank.fillCardId)
        ? tank.fillCardId
        : null;
    // Keyed by the card, so a suggestion taken shows here too.
    final picker = KeyedSubtree(
      key: ValueKey(linked),
      child: DropdownButtonFormField<String?>(
        key: const Key('tank-fill-card-picker'),
        initialValue: linked,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: l10n.enum_equipmentType_fillCard,
          isDense: true,
        ),
        items: [
          DropdownMenuItem<String?>(
            value: null,
            child: Text(l10n.diveLog_tank_fillCardNone),
          ),
          for (final card in cards)
            DropdownMenuItem<String?>(
              value: card.id,
              child: Text(_label(l10n, card), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) {
          if (id == linked) return;
          onChanged(id, id == null ? null : defaultFillsFor(tank.role));
        },
      ),
    );
    if (linked == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Spacing.s12),
        child: picker,
      );
    }
    final count = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.equipment_fillCard_sectionTitle),
        const SizedBox(width: Spacing.s8),
        FillCountStepper(
          value: tank.fillCardFills ?? 1,
          min: 1,
          onChanged: (fills) => onChanged(linked, fills),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s12),
      child: LayoutBuilder(
        // Beside the card the count would cut its name and what is left of
        // it on a phone.
        builder: (context, constraints) => constraints.maxWidth < _sideBySide
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  picker,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: count,
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: picker),
                  const SizedBox(width: Spacing.s16),
                  count,
                ],
              ),
      ),
    );
  }

  /// The card's name, what is left of it and an expiry near the dive's day.
  String _label(AppLocalizations l10n, EquipmentItem card) => [
    card.name,
    fillCardLeftText(l10n, choices.usages[card.id]!),
    ?fillCardExpiryText(
      l10n,
      card.fillCardExpiresOn,
      today: DateTime.now(),
      formatDate: units.formatDate,
    ),
  ].join(' · ');
}

/// Offers the card a cylinder was most likely filled from (issue #6093).
/// Nothing is linked until the diver takes it, unlike a trip cylinder: a
/// cylinder dived twice on one fill took nothing from the card the second
/// time, and only the diver knows.
class TankFillCardSuggestion extends StatelessWidget {
  const TankFillCardSuggestion({
    super.key,
    required this.card,
    required this.usage,
    required this.onUse,
    required this.onDismiss,
  });

  final EquipmentItem card;
  final FillCardUsage usage;
  final VoidCallback onUse;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Row(
      key: const Key('tank-fill-card-suggestion'),
      children: [
        Icon(Icons.auto_awesome, size: 16, color: theme.colorScheme.primary),
        const SizedBox(width: Spacing.s8),
        Expanded(
          child: Text(
            l10n.diveLog_tank_fillCardSuggest(
              card.name,
              fillCardLeftText(l10n, usage),
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        TextButton(onPressed: onUse, child: Text(l10n.diveLog_edit_tripUse)),
        IconButton(
          icon: const Icon(Icons.close, size: 18),
          tooltip: l10n.common_action_dismiss,
          onPressed: onDismiss,
        ),
      ],
    );
  }
}
