import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:submersion/core/services/files/picked_file_materializer.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// The image files a photo can be picked from on disk: what package:image
/// decodes, plus HEIC and HEIF, which the platform codec reads where it can
/// (issue #5790).
const List<String> kImageFileExtensions = [
  'jpg',
  'jpeg',
  'png',
  'heic',
  'heif',
  'webp',
  'tif',
  'tiff',
];

/// [kImageFileExtensions] less TIFF, for a flow that reads the file through
/// the platform's own codecs rather than package:image: the profile photo
/// crop preview (the engine) and the logbook scan (the native recognizer).
/// Android reads no TIFF, so offering one there could only fail.
const List<String> kPlatformImageFileExtensions = [
  'jpg',
  'jpeg',
  'png',
  'heic',
  'heif',
  'webp',
];

/// An image file's bytes and its name, whose extension picks the decoder.
typedef PickedImageFile = ({Uint8List bytes, String name});

/// Opens the system's file browser for one image file; null when the diver
/// backs out.
///
/// FileType.custom, never FileType.image: on Android FileType.image sends
/// ACTION_GET_CONTENT for image/*, which recent Android answers with the
/// same photo picker as the gallery, and on iOS it opens the photo library.
/// A custom type opens ACTION_OPEN_DOCUMENT and the Files browser, which
/// reach Downloads, Drive and removable storage.
///
/// [extensions] are the formats offered: every one the encode path reads
/// unless the caller narrows them to what it can read.
///
/// Sealed in demo mode, as every media import is.
Future<PickedImageFile?> pickImageFile({
  List<String> extensions = kImageFileExtensions,
}) async {
  DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.mediaImport);
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: extensions,
  );
  if (file == null) return null;
  // Read through the handle: an Android SAF pick has no path.
  return (bytes: await file.readAsBytes(), name: file.name);
}

/// [pickImageFile] for a caller that reads the photo from disk: the picked
/// file's local path, copied out of an Android SAF handle that has none.
Future<String?> pickImageFilePath({
  List<String> extensions = kImageFileExtensions,
}) async {
  DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.mediaImport);
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: extensions,
  );
  if (file == null) return null;
  final local = await materializePickedFiles([file]);
  return local.isEmpty ? null : local.first.path;
}
