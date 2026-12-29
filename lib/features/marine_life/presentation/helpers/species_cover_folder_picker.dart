import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('pickSpeciesCoverFolder');

/// The OS folder dialog; a seam for tests. Null when cancelled.
final speciesCoverFolderPickerProvider = Provider<Future<String?> Function()>(
  // coverage:ignore-start
  // Opens a native dialog.
  (ref) =>
      () => FilePicker.getDirectoryPath(),
  // coverage:ignore-end
);

/// Asks for the folder species covers come from (issue #5694). Null when the
/// diver cancels, in demo mode, or when the dialog cannot open, such as on a
/// Linux desktop without a file chooser. The last two say so.
Future<String?> pickSpeciesCoverFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) return null;
  try {
    return await ref.read(speciesCoverFolderPickerProvider)();
  } catch (e, stackTrace) {
    _log.error(
      'Could not open the folder dialog',
      error: e,
      stackTrace: stackTrace,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.common_error_tryAgain)),
      );
    }
    return null;
  }
}
