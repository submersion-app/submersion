import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stages_builder.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_review_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Under the gear editor's brand and model: that the built-in equipment
/// catalogue has the model typed, and the way to review it (issue #5118).
/// The review never opens by itself.
///
/// With nothing left to offer ([showOfferLine]), a linked item shows that
/// it is linked instead, with Unlink: the one way to unlink an item whose
/// record has no manufacturer pages, since the item page shows no card for
/// it. Only while Save would keep the link ([catalogueIdAfterRename]): a
/// brand and model that now name another record or none unlink at Save.
/// Nothing shows while the catalogue loads.
class GearCatalogueOfferLine extends ConsumerWidget {
  const GearCatalogueOfferLine({super.key, required this.session});

  final EditSession<EquipmentItem> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogue = ref.watch(equipmentCatalogueProvider).value;
    if (catalogue == null || session.isDisposed) return const SizedBox.shrink();
    // A regulator set is compared with its first stage (issue #5807).
    return FirstStagesBuilder(
      item: session.working,
      session: session,
      builder: (context, firstStages) =>
          firstStages == null || session.isDisposed
          ? const SizedBox.shrink()
          : _line(context, catalogue, firstStages),
    );
  }

  Widget _line(
    BuildContext context,
    EquipmentCatalogue catalogue,
    List<EquipmentItem> firstStages,
  ) {
    final working = session.working;
    final record = catalogue.resolve(
      working.type,
      working.brand,
      working.model,
    );
    final offer = record == null
        ? null
        : offerForGear(
            working,
            record,
            firstStages: firstStages,
            catalogueDate: catalogue.generatedAt,
          );
    final l10n = context.l10n;
    if (offer != null && showOfferLine(working, offer)) {
      // A linked item hears that its record changed (issue #5218).
      final updated = working.catalogueId == record!.id && offer.hasUpdates;
      return _Line(
        text: updated
            ? l10n.equipment_catalogue_updatedLine
            : l10n.equipment_catalogue_offerLine,
        action: TextButton(
          key: const ValueKey('gear-catalogue-review'),
          style: _Line.buttonStyle,
          onPressed: () async {
            final result = await showGearCatalogueReview(context, offer);
            if (result != null) {
              holdGearCatalogueReview(
                session,
                offer,
                result,
                firstStage: firstStageFor(record, firstStages),
              );
            }
          },
          child: Text(l10n.equipment_catalogue_review),
        ),
      );
    }
    if (catalogueIdAfterRename(working, catalogue) != null) {
      return _Line(
        text: l10n.equipment_catalogue_linkedLine,
        action: TextButton(
          key: const ValueKey('gear-catalogue-unlink'),
          style: _Line.buttonStyle,
          onPressed: () => holdGearCatalogueUnlink(session),
          child: Text(l10n.equipment_catalogue_unlink),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// A muted line with one compact action beside it.
class _Line extends StatelessWidget {
  const _Line({required this.text, required this.action});

  final String text;
  final Widget action;

  static final buttonStyle = TextButton.styleFrom(
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.compact,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Spacing.s8,
        children: [
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          action,
        ],
      ),
    );
  }
}
