import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/tank_regulator_gear.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/helpers/gear_expansion.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _log = LoggerService('DiveTankRegulatorGear');

/// Adds the regulators a cylinder edit newly chose ([before] to [after]) to
/// the sitting's gear, as an own cylinder joins it (issue #5508), so the
/// Equipment card lists every regulator the dive was breathed through. One
/// already in the gear stays as it is, and one no longer in the library
/// adds nothing.
///
/// One taken off every cylinder again before the add lands is not added.
/// Save waits for it. A failed read leaves the regulator on its cylinder,
/// where its dives and service clocks already count it, and is logged.
Future<void> addTankRegulatorsToSitting(
  ProviderRead read,
  EditSession<Dive> session, {
  required List<DiveTank> before,
  required List<DiveTank> after,
}) {
  final inGear = {
    for (final link in session.valueOf(diveGearField)) link.item.id,
  };
  final ids = [
    for (final id in regulatorsNewlyOnTanks(before, after))
      if (!inGear.contains(id)) id,
  ];
  if (ids.isEmpty) return Future.value();
  // The diver may change the cylinder again while this reads: a regulator
  // taken off by then is no longer theirs to add.
  Set<String> onCylinders() => {
    for (final tank in session.valueOf(diveTanksField)) ...tank.regulatorIds,
  };
  final run = () async {
    try {
      final fetched = <EquipmentItem>[
        for (final id in ids) ?await read(equipmentItemProvider(id).future),
      ];
      if (session.isDisposed || session.isFrozen) return;
      // One add each, so taking one regulator off does not drop the others.
      // The adds run one after another; each is dropped, before it starts
      // or while its parts are read, once its regulator is on no cylinder.
      await Future.wait([
        for (final item in fetched)
          addGearToSitting(read, session, [
            item,
          ], stillWanted: () => onCylinders().contains(item.id)),
      ]);
    } catch (error, stackTrace) {
      _log.warning(
        'Adding a cylinder\'s regulators to the dive\'s gear failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }();
  session.track(run);
  return run;
}
