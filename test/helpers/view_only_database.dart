import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/services/database_service.dart';

/// [setUpTestDatabase] with the lock a browser opens its database behind
/// (issue #4165). It lets everything through until
/// `ViewOnlyMode.instance.debugActive` is set, so seed first.
Future<AppDatabase> setUpViewOnlyTestDatabase() async {
  final db = AppDatabase(
    NativeDatabase.memory(
      setup: registerAppSqlFunctions,
    ).interceptWith(ViewOnlyWriteGuard()),
  );
  DatabaseService.instance.setTestDatabase(db);
  return db;
}
