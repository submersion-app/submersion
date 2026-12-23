import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/app_directories.dart';

/// One file in its own folder under the application support directory.
///
/// Not a preference: Android copies those to a new phone, and two phones would
/// then share an installation ID. The folder is excluded in
/// `backup_rules.xml` and `data_extraction_rules.xml`; Apple devices are told
/// through `keepOutOfBackup`.
class ProblemReportStorage {
  ProblemReportStorage({
    String? directory,
    Future<void> Function(String folder)? keepOutOfBackup,
  }) : _directory = directory,
       _keepOutOfBackup = keepOutOfBackup;

  final String? _directory;
  Future<void> Function(String folder)? _keepOutOfBackup;

  Future<File> _file() async => File(
    p.join(
      _directory ?? await AppDirectories.support(),
      'problem_report',
      'reports.json',
    ),
  );

  /// The stored text, or null when nothing was stored.
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  /// Replaces the stored text. The rename keeps a crash from leaving half.
  /// [keepStored] moves the old text aside instead, but only once the new one
  /// is on disk: a full disk must not cost both.
  Future<void> write(String text, {bool keepStored = false}) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // The folder keeps the mark, so once is enough.
    final keepOutOfBackup = _keepOutOfBackup;
    _keepOutOfBackup = null;
    await keepOutOfBackup?.call(file.parent.path);
    final partial = File('${file.path}.tmp');
    await partial.writeAsString(text, flush: true);
    if (keepStored && await file.exists()) {
      await file.rename('${file.path}.damaged');
    }
    await partial.rename(file.path);
  }
}
