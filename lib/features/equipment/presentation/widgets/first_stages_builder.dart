import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_components_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Builds with the first stages [item] is assembled from (issue #5807), as
/// its page shows them now: the parts and the first-stage values [session]
/// holds while it is being edited, else what is stored.
///
/// The list is empty for anything that is not a regulator set. It is null
/// while a regulator's parts are still being read, when nobody can say
/// whose the values are; parts that cannot be read count as none.
class FirstStagesBuilder extends ConsumerWidget {
  const FirstStagesBuilder({
    super.key,
    required this.item,
    required this.session,
    required this.builder,
  });

  final EquipmentItem item;
  final EditSession<EquipmentItem>? session;
  final Widget Function(BuildContext context, List<EquipmentItem>? stages)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item.type != EquipmentType.regulator) return builder(context, const []);
    final session = this.session;
    if (session == null || session.isDisposed) {
      return builder(context, _stages(ref, null));
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        session,
        gearItemComponentsList.changes(session),
      ]),
      builder: (context, _) =>
          builder(context, _stages(ref, session.isDisposed ? null : session)),
    );
  }

  List<EquipmentItem>? _stages(
    WidgetRef ref,
    EditSession<EquipmentItem>? session,
  ) {
    final stored = ref.watch(equipmentComponentsProvider(item.id));
    final parts =
        (session == null ? null : gearItemComponentsList.current(session)) ??
        stored.value ??
        (stored.isLoading ? null : const <EquipmentComponent>[]);
    if (parts == null) return null;
    return [
      for (final part in firstStagesOf(item, parts))
        _inSitting(
          session,
          // The part's own copy is read with the parts, which a change to
          // its attributes alone does not refresh.
          ref.watch(equipmentItemProvider(part.id)).value ?? part,
        ),
    ];
  }

  EquipmentItem _inSitting(
    EditSession<EquipmentItem>? session,
    EquipmentItem stage,
  ) => session == null ? stage : firstStageInSitting(session, stage);
}
