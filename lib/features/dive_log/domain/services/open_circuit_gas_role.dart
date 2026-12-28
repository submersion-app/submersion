import 'package:submersion/core/constants/app_enums.dart';

/// The O2 percentage at or above which a gas with no reported usage is a deco
/// gas. The dive computer download and the Diving Log import (issue #6230)
/// both read it here, so the two never disagree on it.
const double decoMinO2Percent = 41.0;

/// The open-circuit role (as its `.name`) for a gas with no usage tag: deco at
/// [decoMinO2Percent] O2 or more, back gas below it. Before #2319 this was
/// also the role of every pressureless gas on a rebreather dive, so a re-parse
/// can tell that importer's guess from a role the diver chose (issue #3668).
String openCircuitGasRole(double o2Percent) =>
    o2Percent >= decoMinO2Percent ? TankRole.deco.name : TankRole.backGas.name;
