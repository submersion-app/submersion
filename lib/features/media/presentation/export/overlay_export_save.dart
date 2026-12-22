import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// The album exports go into, as other saved images do.
const exportAlbum = 'Submersion';

/// Saves exported [files] where this device keeps photos (issue #5143):
/// the photo library's [exportAlbum] on iOS, Android and macOS, else a
/// folder the diver picks, keeping any file already there under its name.
/// False when the diver cancels the folder picker.
Future<bool> saveExportedFiles(
  List<XFile> files, {
  bool? toLibrary,
  Future<void> Function(String path, {required bool video})? putInLibrary,
  Future<String?> Function()? pickFolder,
}) async {
  // The flow says so before this; refused here too, as every save is.
  DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.share);
  final library =
      toLibrary ??
      (HostPlatform.isIOS || HostPlatform.isAndroid || HostPlatform.isMacOS);
  if (library) {
    final put = putInLibrary ?? _putInGallery;
    // Each file on its own: one the library refuses does not keep the rest
    // out, nor make those saved read as lost.
    Object? firstError;
    StackTrace? firstTrace;
    var saved = 0;
    for (final file in files) {
      try {
        await put(file.path, video: _isVideo(file));
        saved++;
      } on Object catch (e, stackTrace) {
        firstError ??= e;
        firstTrace ??= stackTrace;
      }
    }
    if (saved == 0 && firstError != null) {
      Error.throwWithStackTrace(firstError, firstTrace!);
    }
    return true;
  }
  final folder = await (pickFolder ?? FilePicker.getDirectoryPath)();
  if (folder == null) return false;
  for (final file in files) {
    final name = file.name.isNotEmpty ? file.name : p.basename(file.path);
    await File(file.path).copy(_freeName(folder, name));
  }
  return true;
}

bool _isVideo(XFile file) =>
    (file.mimeType ?? '').startsWith('video/') ||
    p.extension(file.path).toLowerCase() == '.mp4';

Future<void> _putInGallery(String path, {required bool video}) async {
  if (!await Gal.hasAccess(toAlbum: true)) {
    await Gal.requestAccess(toAlbum: true);
  }
  if (video) {
    await Gal.putVideo(path, album: exportAlbum);
  } else {
    await Gal.putImage(path, album: exportAlbum);
  }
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
