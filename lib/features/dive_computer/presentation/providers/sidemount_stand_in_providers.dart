import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_computer/data/services/sidemount_stand_in_sweep.dart';

/// The sweep that fixes a computer's past dives with its sidemount stand-in
/// setting (issue #5484).
final sidemountStandInSweepProvider = Provider<SidemountStandInSweep>(
  (ref) => SidemountStandInSweep(db: DatabaseService.instance.database),
);
