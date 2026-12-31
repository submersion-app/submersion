import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/export/shared/save_files_to_folder.dart';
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
  return saveFilesToFolder(files, pickFolder: pickFolder);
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
