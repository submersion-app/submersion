import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_computer/data/services/backup_cylinder_sweep.dart';

/// Removes the extra cylinders a backup computer added (issue #6410).
final backupCylinderSweepProvider = Provider<BackupCylinderSweep>(
  (ref) => BackupCylinderSweep(db: DatabaseService.instance.database),
);
