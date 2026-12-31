import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

/// Runs [use] with a local path for [file]: its own path, or a temporary
/// copy of its bytes, named as the original, when it has none (a content
/// URI from Android's picker or some iOS providers). The copy is removed
/// afterwards.
///
/// The copy streams to disk, so it adds no whole-file buffer of its own
/// (bytes a picker already delivered are held before this runs). With
/// [maxBytes], a copy that would pass it stops there and throws what
/// [tooLarge] returns, before [use] runs (issue #5759).
Future<T> withLocalPath<T>(
  PlatformFile file,
  Future<T> Function(String path) use, {
  int? maxBytes,
  Object Function()? tooLarge,
}) async {
  final own = file.path;
  if (own != null) return use(own);
  final dir = await Directory.systemTemp.createTemp('picked_file_');
  try {
    final copy = p.join(dir.path, p.basename(file.name));
    final sink = File(copy).openWrite();
    try {
      var written = 0;
      await for (final chunk in file.readAsByteStream()) {
        written += chunk.length;
        if (maxBytes != null && written > maxBytes) {
          throw tooLarge?.call() ??
              StateError('picked file is larger than $maxBytes bytes');
        }
        sink.add(chunk);
      }
    } finally {
      await sink.close();
    }
    return await use(copy);
  } finally {
    await dir.delete(recursive: true);
  }
}
