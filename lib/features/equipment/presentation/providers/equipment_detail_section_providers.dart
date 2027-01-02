import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The sections of a gear item's page as the diver has them for one type of
/// gear: the shared order and choice (issue #4975) with the type's own
/// differences on top (issue #4185).
///
/// Every reader of the page's sections goes through this, so the page, its
/// add strip and a new item's page agree.
final equipmentDetailSectionsForTypeProvider = Provider.autoDispose
    .family<List<EquipmentDetailSectionConfig>, EquipmentType>((ref, type) {
      final shared = ref.watch(
        settingsProvider.select((s) => s.equipmentDetailSections),
      );
      final byType = ref.watch(
        settingsProvider.select((s) => s.equipmentTypeSections),
      );
      return byType.applyTo(shared, type);
    });
