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
/// Only a role the file read off the transmitter's name ([parsedRoleSource]
/// `TankRoleSource.transmitterName`) qualifies: that is the Shearwater Cloud
/// case. A parser that states the role outright (Subsurface, Diving Log)
/// stored it from the first import, so a back gas there is the diver's own
/// choice, even one made before hand-set fields were recorded (#5801). The
/// cylinder takes the role with that source, which leaves it open to the
/// transmitter registry and the bailout check (#2595, #3307).
bool upgradesToSupplyRole({
  required String? storedRole,
  required String? storedRoleSource,
  required String? parsedRole,
  required String? parsedRoleSource,
}) =>
    storedRoleSource == null &&
    storedRole == TankRole.backGas.name &&
    parsedRoleSource == TankRoleSource.transmitterName.name &&
    (parsedRole == TankRole.oxygenSupply.name ||
        parsedRole == TankRole.diluent.name);
