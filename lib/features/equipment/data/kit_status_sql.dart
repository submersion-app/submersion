import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/equipment_location_sql.dart';

/// `EquipmentItem.isOutsideKit` as SQL over the equipment row [alias]: on the
/// wishlist (#2025), or a rental the diver does not keep with their own gear
/// (#3326), whose switch is stored in is_active.
String outsideKitSql(String alias) =>
    "($alias.status = 'wanted' OR ${rentalNotKeptSql(alias)})";

/// A rental the diver does not keep with their own gear, over the equipment
/// row [alias]: for a query that says nothing about the wishlist.
String rentalNotKeptSql(String alias) =>
    "($alias.status = '$rentalStatusName' AND $alias.is_active = 0)";

/// [outsideKitSql] for a Drift query over [t].
Expression<bool> outsideKit($EquipmentTable t) =>
    t.status.equals(EquipmentStatus.wanted.name) |
    (t.status.equals(EquipmentStatus.rental.name) & t.isActive.equals(false));
