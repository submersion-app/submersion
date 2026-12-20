import 'package:submersion/core/constants/enums.dart';

/// Whether a stored cylinder takes the rebreather oxygen supply or diluent
/// role that a resync from its Shearwater Cloud file reads (issue #5933).
///
/// Before that role every such import stored both supply cylinders as back
/// gas, while a resync writes the file's corrected gas onto them, so the
/// oxygen cylinder would end up a back gas holding pure oxygen. Only that
/// default is replaced, by the rule [upgradesToHydrotank] follows: a stored
/// back gas with no recorded role source. Any other stored role is the
/// diver's and stays.
///
/// The file reads the role off the transmitter's name, so the cylinder takes
/// it with that source (`TankRoleSource.transmitterName`), which leaves it
/// open to the transmitter registry and the bailout check (#2595, #3307).
bool upgradesToSupplyRole({
  required String? storedRole,
  required String? storedRoleSource,
  required String? parsedRole,
}) =>
    storedRoleSource == null &&
    storedRole == TankRole.backGas.name &&
    (parsedRole == TankRole.oxygenSupply.name ||
        parsedRole == TankRole.diluent.name);
