import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_gear_index.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

/// The diver's items by the catalogue record each is linked to (issue
/// #5301): every item their gear list shows, their own and those shared
/// with them, in every status ([catalogueGearIndex]).
final catalogueGearByRecordProvider =
    FutureProvider<Map<String, List<EquipmentItem>>>((ref) async {
      final items = await ref.watch(allEquipmentProvider.future);
      final catalogue = await ref.watch(equipmentCatalogueProvider.future);
      return catalogueGearIndex(items, catalogue);
    });
