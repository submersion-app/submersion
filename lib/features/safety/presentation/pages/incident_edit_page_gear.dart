part of 'incident_edit_page.dart';

/// A dialog result that can carry "none" (null id) as a real choice, which
/// a bare nullable String could not tell apart from a dismissed dialog.
class _EquipmentChoice {
  final String? equipmentId;
  const _EquipmentChoice(this.equipmentId);
}

/// One row of the gear picker: the item's name with its service status, so
/// a diver linking an incident sees whether that gear is also overdue, or
/// that it was not theirs (#3326).
class _GearOption extends StatelessWidget {
  final EquipmentItem item;
  const _GearOption({required this.item});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          item.isNotOwned
              ? '${item.name} · ${context.l10n.enum_equipmentStatus_notOwned}'
              : item.name,
        ),
      ),
      const SizedBox(width: Spacing.s8),
      ServiceStatusIndicatorFor(
        equipmentId: item.id,
        density: ServiceIndicatorDensity.dot,
      ),
    ],
  );
}

/// The chosen item's name, or [none]; resolves the name through the item
/// provider so the form never blocks on it.
class _EquipmentName extends ConsumerWidget {
  final String? equipmentId;
  final String none;
  const _EquipmentName({required this.equipmentId, required this.none});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = equipmentId;
    if (id == null) return Text(none);
    final item = ref.watch(equipmentItemProvider(id)).value;
    return Text(item?.name ?? id);
  }
}
