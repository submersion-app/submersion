import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

const _log = LoggerService('SettingsOfDiver');

/// Whether [diverId] names a diver other than the active one (issue #2050).
bool isOtherDiver(Ref ref, String? diverId) =>
    diverId != null &&
    diverId.isNotEmpty &&
    diverId != ref.read(currentDiverIdProvider);

/// The settings of the diver dives are imported for: the live settings for
/// null, empty or the active diver, another diver's saved settings (the
/// defaults when they have none), or null when those cannot be read.
/// [fallbackNote] says in the log what the caller does then.
Future<AppSettings?> settingsOfDiver(
  Ref ref,
  String? diverId, {
  required String fallbackNote,
}) async {
  if (!isOtherDiver(ref, diverId)) return ref.read(settingsProvider);
  try {
    return await ref
            .read(diverSettingsRepositoryProvider)
            .getSettingsForDiver(diverId!) ??
        const AppSettings();
  } catch (e, stackTrace) {
    _log.error(
      'Could not read the settings of $diverId; $fallbackNote',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}
