import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// Copies [files] into a folder the diver picks, keeping any file already
/// there under its name. False when the picker is cancelled; a folder that
/// cannot be written throws.
///
/// Stands in for the share sheet where `canShareFiles` is false. The files
/// are copied on disk, so a long video is never held in memory, which the
/// save dialog (it takes only bytes) would need.
Future<bool> saveFilesToFolder(
  List<XFile> files, {
  String? dialogTitle,
  Future<String?> Function()? pickFolder,
}) async {
  DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.share);
  final folder = pickFolder != null
      ? await pickFolder()
      : await FilePicker.getDirectoryPath(dialogTitle: dialogTitle);
  if (folder == null) return false;
  for (final file in files) {
    final name = file.name.isNotEmpty ? file.name : p.basename(file.path);
    await File(file.path).copy(_freeName(folder, name));
  }
  return true;
}

/// [name] in [folder], or `name (2)`, `name (3)`... when it is taken.
String _freeName(String folder, String name) {
  final stem = p.basenameWithoutExtension(name);
  final ext = p.extension(name);
  var candidate = p.join(folder, name);
  for (var n = 2; File(candidate).existsSync(); n++) {
    candidate = p.join(folder, '$stem ($n)$ext');
  }
  return candidate;
}
