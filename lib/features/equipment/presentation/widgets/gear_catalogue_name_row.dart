import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/catalogue_name_field.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// From this width, at the normal text size, the brand and the model sit
/// side by side: each then still has the 288 a whole card has on a phone,
/// with the gap and the catalogue button taken off.
const double kGearNameRowTwoColumnMinWidth = 640;

/// The gear editor's brand and model fields, suggesting names from the
/// built-in equipment catalogue and the diver's own brands (issue #5118).
///
/// Side by side where there is room, stacked where a model name would be cut
/// off (issue #6388): on a phone, or with large text.
class GearCatalogueNameRow extends ConsumerStatefulWidget {
  const GearCatalogueNameRow({
    super.key,
    required this.type,
    required this.brand,
    required this.model,
    this.onBrowse,
  });

  final EquipmentType type;
  final TextEditingController brand;
  final TextEditingController model;

  /// Opens the catalogue browser to pick the model (issue #5301); null
  /// leaves the button out.
  final VoidCallback? onBrowse;

  @override
  ConsumerState<GearCatalogueNameRow> createState() =>
      _GearCatalogueNameRowState();
}

class _GearCatalogueNameRowState extends ConsumerState<GearCatalogueNameRow> {
  // The fields move between the two layouts with their focus, so turning
  // the phone while typing does not close the keyboard.
  final _brandKey = GlobalKey();
  final _modelKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalogue =
        ref.watch(equipmentCatalogueProvider).value ?? EquipmentCatalogue.empty;
    final diverBrands = <String>[
      for (final item
          in ref.watch(activeEquipmentProvider).value ??
              const <EquipmentItem>[])
        ?item.brand,
    ];
    final brandField = KeyedSubtree(
      key: _brandKey,
      child: CatalogueNameField(
        key: const ValueKey('gear-edit-brand'),
        controller: widget.brand,
        label: l10n.equipment_edit_brandLabel,
        icon: Icons.business,
        suggestionsFor: (typed) =>
            brandSuggestions(catalogue, widget.type, diverBrands, typed),
      ),
    );
    final modelField = Expanded(
      child: KeyedSubtree(
        key: _modelKey,
        child: CatalogueNameField(
          key: const ValueKey('gear-edit-model'),
          controller: widget.model,
          label: l10n.equipment_edit_modelLabel,
          icon: Icons.info_outline,
          suggestionsFor: (typed) => modelSuggestions(
            catalogue,
            widget.type,
            widget.brand.text,
            typed,
          ),
        ),
      ),
    );
    final browseButton = widget.onBrowse != null && !catalogue.isEmpty
        ? IconButton(
            key: const ValueKey('gear-catalogue-browse'),
            icon: const Icon(Icons.menu_book_outlined),
            tooltip: l10n.equipment_catalogueBrowser_menu,
            onPressed: widget.onBrowse,
          )
        : null;
    // By how much the fields' text grows, not the width itself: Android's
    // scaler hardly enlarges a size as large as a width.
    final fontSize = Theme.of(context).textTheme.bodyLarge?.fontSize ?? 16;
    final textGrowth =
        MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
    final sideBySideFrom = kGearNameRowTwoColumnMinWidth * textGrowth;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= sideBySideFrom) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: brandField),
              const SizedBox(width: Spacing.s16),
              modelField,
              ?browseButton,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            brandField,
            const SizedBox(height: Spacing.s16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [modelField, ?browseButton],
            ),
          ],
        );
      },
    );
  }
}
