import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';

/// Starts [diveId] at its entry time where the v443 repair would, once a
/// data source has left it by removal, split or separation (issue #5702).
///
/// The rung leaves a filled plan alone while another computer sits at an
/// offset from its planned start. With that source gone the dive has the
/// shape the repair fixes, and every peer's sync apply of the touched dive
/// repairs it without a stamp, so this device has to as well or it alone
/// lists the dive at the planned guess. Called inside the operation's
/// transaction, so undoing the operation takes the start back with the
/// rest. Raw SQL, which Drift's streams do not see.
Future<void> repairStartAfterSourceLeft(AppDatabase db, String diveId) async {
  if (await repairDiveStartTimes(db, diveIds: [diveId]) > 0) {
    db.notifyUpdates({TableUpdate.onTable(db.dives)});
  }
}
