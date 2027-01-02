import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/presentation/editing/equipment_detail_section_cards.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_condition_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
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

/// Whether the choice for [type] offers section [id]: one its gear can have,
/// and the sharing history only with two or more profiles.
bool equipmentTypeOffersSection(
  EquipmentDetailSectionId id,
  EquipmentType type, {
  required bool multipleDivers,
}) =>
    equipmentDetailSectionAppliesToType(id, type) &&
    (id != EquipmentDetailSectionId.sharingHistory || multipleDivers);

/// The types of gear whose sections differ from the shared choice now, each
/// with what it shows (true) or hides (false) otherwise, in the type order.
final equipmentTypeSectionDifferencesProvider =
    Provider.autoDispose<
      Map<EquipmentType, Map<EquipmentDetailSectionId, bool>>
    >((ref) {
      final shared = ref.watch(
        settingsProvider.select((s) => s.equipmentDetailSections),
      );
      final byType = ref.watch(
        settingsProvider.select((s) => s.equipmentTypeSections),
      );
      final multipleDivers = ref.watch(hasMultipleDiversProvider);
      return {
        for (final type in kCanonicalTypeOrder)
          if (byType.differencesOf(
                type,
                shared,
                offered: (id, type) => equipmentTypeOffersSection(
                  id,
                  type,
                  multipleDivers: multipleDivers,
                ),
              )
              case final differences when differences.isNotEmpty)
            type: differences,
      };
    });

/// Whether the item's page shows its hidden sections all the same, for as
/// long as the page is open. A change to the choice of sections ends it, so
/// the page shows what the diver has just chosen.
final hiddenEquipmentSectionsShownProvider = StateProvider.autoDispose
    .family<bool, String>((ref, equipmentId) {
      ref.watch(settingsProvider.select((s) => s.equipmentTypeSections));
      ref.watch(
        settingsProvider.select(
          (s) => [
            for (final section in s.equipmentDetailSections)
              if (!section.visible) section.id.name,
          ].join(','),
        ),
      );
      return false;
    });

/// Whether the item has an active condition finding of caution or more. Such
/// a finding shows even when the diver hides the Condition section: hiding
/// never hides a safety signal.
final hasActiveConditionWarningProvider = Provider.autoDispose
    .family<bool, String>((ref, equipmentId) {
      if (!ref.watch(conditionEngineEnabledProvider)) return false;
      final disabled = ref.watch(
        settingsProvider.select((s) => s.conditionDisabledRules),
      );
      final findings = ref.watch(equipmentConditionProvider(equipmentId)).value;
      return findings?.any(
            (f) =>
                f.dismissedAt == null &&
                f.severity != ConditionSeverity.info &&
                !disabled.contains(f.ruleId.dbValue),
          ) ??
          false;
    });
