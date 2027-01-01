import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/features/species_id/data/services/transient_downloads.dart';

/// The download a Find species run is looking at with Download, check,
/// then delete again (issue #5127), kept in a small file of its own on
/// this device: a run the app was closed in never reaches its release, so
/// the next start removes what it left ([clearLeftoverDownload]).
///
/// One item at a time: the dives' run looks at one item at a time.
class TransientDownloadJournal implements DownloadNotes {
  TransientDownloadJournal(this._directory);

  static const fileName = 'species_transient_download.json';

  final Future<Directory> Function() _directory;

  Future<File> _file() async =>
      File(p.join((await _directory()).path, fileName));

  @override
  Future<void> held(String mediaId, List<String> keys) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({'mediaId': mediaId, 'keys': keys}),
      flush: true,
    );
  }

  @override
  Future<void> released() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }

  /// The item noted, or null with none or one that cannot be read.
  Future<TransientDownloadNote?> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return null;
      final id = decoded['mediaId'];
      final keys = decoded['keys'];
      if (id is! String || keys is! List) return null;
      return (
        mediaId: id,
        keys: [
          for (final k in keys)
            if (k is String) k,
        ],
      );
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }
}
