/// The stored status of a rental, `EquipmentStatus.rental.name`, for the
/// hand-written SQL that leaves rentals out of location tracking.
const rentalStatusName = 'rental';

/// The current location id of the item whose id is [equipmentIdExpr] (a
/// column such as `e.id`, or a query-language `{r}.id` token), or NULL for
/// no moves, a cleared location, or a place since deleted.
///
/// The one place the newest-move order lives in SQL: moved_at, then
/// created_at, then id, each descending, mirroring
/// `compareMovesNewestFirst`. The list, the filter and the detail card all
/// read through it, so they never disagree about where an item is.
///
/// NULL for a rental too (issue #5838): gear that is not the diver's is not
/// tracked by place, and its moves from before it was a rental stay stored
/// and count again once it is the diver's.
String currentLocationIdSql(String equipmentIdExpr) =>
    '(SELECT m.location_id FROM equipment_location_moves m '
    'WHERE m.equipment_id = $equipmentIdExpr '
    'AND NOT EXISTS (SELECT 1 FROM equipment rental_e '
    'WHERE rental_e.id = $equipmentIdExpr '
    "AND rental_e.status = '$rentalStatusName') "
    'ORDER BY m.moved_at DESC, m.created_at DESC, m.id DESC LIMIT 1)';
