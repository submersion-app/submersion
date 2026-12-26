import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

const _log = LoggerService('SettingsOfDiver');

/// How the functions below read a provider: a `Ref`'s own `read`, or that of
/// a container that outlives it.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// Whether [diverId] names a diver other than the active one (issue #2050).
bool isOtherDiver(ProviderReader read, String? diverId) =>
    diverId != null &&
    diverId.isNotEmpty &&
    diverId != read(currentDiverIdProvider);

/// The settings of the diver dives are imported for: the live settings for
/// null, empty or the active diver, another diver's saved settings (the
/// defaults when they have none), or null when those cannot be read.
/// [fallbackNote] says in the log what the caller does then.
Future<AppSettings?> settingsOfDiver(
  ProviderReader read,
  String? diverId, {
  required String fallbackNote,
}) async {
  if (!isOtherDiver(read, diverId)) return read(settingsProvider);
  try {
    return await read(
          diverSettingsRepositoryProvider,
        ).getSettingsForDiver(diverId!) ??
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
