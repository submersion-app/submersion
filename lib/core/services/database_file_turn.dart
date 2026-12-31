import 'package:submersion/core/platform/data_isolation/file_turn_io.dart';

/// Runs [action] while nobody else in a turn of their own reads or replaces
/// the database file at [dbPath], or throws a `FileSystemException` after
/// waiting [limit].
///
/// For whoever swaps the file, from closing it to opening the new one, and for
/// a reader in another engine (a voice question), from its first look at the
/// file to its close. The file is missing in the middle of a swap: a reader
/// arriving then would create an empty logbook, and leave its journal beside
/// the new one.
///
/// The default [limit] outlasts a voice question. The lock file stays beside
/// the database and holds nothing.
Future<T> inDatabaseFileTurn<T>(
  String dbPath,
  Future<T> Function() action, {
  Duration limit = const Duration(seconds: 15),
}) => inFileTurn('$dbPath.turn', action, limit: limit);
