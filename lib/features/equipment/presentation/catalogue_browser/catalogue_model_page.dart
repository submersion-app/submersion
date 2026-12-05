import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_view.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A model's own page: the address `/equipment/catalogue/<id>`, or pushed
/// over the picker with [onPick].
class CatalogueModelPage extends ConsumerWidget {
  const CatalogueModelPage({super.key, required this.recordId, this.onPick});

  final String recordId;
  final ValueChanged<EquipmentCatalogueRecord>? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogue = ref.watch(equipmentCatalogueProvider);
    final record = catalogue.value?.byId(recordId);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          record == null
              ? context.l10n.equipment_catalogueBrowser_title
              : '${record.manufacturer} ${record.model}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: catalogue.isLoading && !catalogue.hasValue
          ? const Center(child: CircularProgressIndicator())
          : CatalogueModelView(recordId: recordId, onPick: onPick),
    );
  }
}
