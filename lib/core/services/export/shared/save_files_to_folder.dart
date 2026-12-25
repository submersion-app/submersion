import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// Copies [files] into a folder the diver picks, keeping any file already
/// there under its name. False when the picker is cancelled.
///
/// Each file is copied on its own: one that cannot be written does not keep
/// the rest out. The first failure is thrown once every file was tried.
///
/// Stands in for the share sheet where `canShareFiles` is false. The files
/// are copied on disk, so a long video is never held in memory, which the
/// save dialog (it takes only bytes) would need.
///
/// Demo mode refuses it as [seal]; null for files that are not logbook data
/// (the diagnostic log), which demo mode lets out.
Future<bool> saveFilesToFolder(
  List<XFile> files, {
  String? dialogTitle,
  DemoSealedFeature? seal = DemoSealedFeature.share,
  Future<String?> Function()? pickFolder,
}) async {
  if (seal != null) DemoModeGate.instance.ensureNotDemo(seal);
  final folder = pickFolder != null
      ? await pickFolder()
      : await FilePicker.getDirectoryPath(dialogTitle: dialogTitle);
  if (folder == null) return false;
  Object? firstError;
  StackTrace? firstTrace;
  for (final file in files) {
    final name = file.name.isNotEmpty ? file.name : p.basename(file.path);
    try {
      await _copyInto(folder, name, File(file.path));
    } on Object catch (e, stackTrace) {
      firstError ??= e;
      firstTrace ??= stackTrace;
    }
  }
  if (firstError != null) {
    Error.throwWithStackTrace(firstError, firstTrace!);
  }
  return true;
}

/// Copies [source] to a name in [folder] nothing else has. A copy that fails
/// leaves nothing behind.
Future<void> _copyInto(String folder, String name, File source) async {
  final target = await _reserveName(folder, name);
  try {
    await source.copy(target.path);
  } on Object {
    try {
      await target.delete();
    } on FileSystemException {
      // The copy's own failure is the one to report.
    }
    rethrow;
  }
}

/// An empty file made as [name] in [folder], or as `name (2)`, `name (3)`...
/// when a file or folder has the name. Making it takes the name, so two saves
/// at once never write to the same one.
Future<File> _reserveName(String folder, String name) async {
  final stem = p.basenameWithoutExtension(name);
  final ext = p.extension(name);
  var candidate = p.join(folder, name);
  for (var n = 2; ; n++) {
    if (await FileSystemEntity.type(candidate) ==
        FileSystemEntityType.notFound) {
      try {
        return await File(candidate).create(exclusive: true);
      } on PathExistsException {
        // Taken since it was looked for.
      }
    }
    candidate = p.join(folder, '$stem ($n)$ext');
  }
}
