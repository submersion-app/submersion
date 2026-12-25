import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';

/// The OS folder dialog; a seam for tests. Null when cancelled.
final speciesCoverFolderPickerProvider = Provider<Future<String?> Function()>(
  // coverage:ignore-start
  // Opens a native dialog.
  (ref) =>
      () => FilePicker.getDirectoryPath(),
  // coverage:ignore-end
);

/// Asks for the folder species covers come from (issue #5694). Null when the
/// diver cancels, or in demo mode, which says why instead.
Future<String?> pickSpeciesCoverFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) return null;
  return ref.read(speciesCoverFolderPickerProvider)();
}
