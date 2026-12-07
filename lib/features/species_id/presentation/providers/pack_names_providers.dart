import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/services/pack_species_renamer.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(PackSpeciesRenamer);

/// The pack's names at app start (issue #5448): the once-a-day check for a
/// republished manifest, which brings names a device with the pack lacks,
/// then the rename of species still named in English. Never throws.
Future<void> namePackSpeciesAtLaunch(ProviderContainer container) async {
  if (!marineLifeIdEnabled) return;
  try {
    await container
        .read(speciesPackControllerProvider.notifier)
        .checkInBackground();
    await container.read(packSpeciesRenameProvider)();
  } on Object catch (e) {
    // A soft restart disposes the container while launch steps still run.
    _log.debug('Pack names at launch stopped', error: e);
  }
}

/// Runs [renamePackSpeciesIn] for this container: what the pack controller
/// calls once names arrive or a pack is installed, and what launch calls.
/// One pass at a time: a call while one runs joins it, so two passes never
/// both read a row in English and write it twice. Tests replace it.
final packSpeciesRenameProvider = Provider<Future<void> Function()>((ref) {
  Future<void>? running;
  return () => running ??= renamePackSpeciesIn(
    ref.container,
  ).whenComplete(() => running = null);
});

/// Renames the diver's species still named in a pack candidate's English
/// name to its name in the app's language (issue #5448), with the
/// installed pack's names. Run at app start and after the names arrive.
/// Does nothing without a pack, without names, or in English, and never
/// throws.
Future<void> renamePackSpeciesIn(ProviderContainer container) async {
  if (!marineLifeIdEnabled) return;
  try {
    // The language must be the diver's, not the placeholder's before their
    // settings load: a rename stored in the wrong one is never undone.
    try {
      await container.read(settingsProvider.notifier).settingsLoaded;
    } on Object {
      return;
    }
    final language = l10nForLocaleTag(
      container.read(localeProvider),
    ).localeName;
    if (language == 'en') return;
    final store = container.read(speciesPackStoreProvider);
    final pack = await store.installed();
    if (pack == null) return;
    final names = await store.readNames(pack);
    if (names.byKey.isEmpty) return;
    final renamed =
        await PackSpeciesRenamer(
          species: container.read(speciesRepositoryProvider),
        ).rename(
          candidates: await store.readCandidates(pack),
          names: names,
          languageCode: language,
        );
    if (renamed > 0) _log.info('Named $renamed species in $language');
  } on Object catch (e) {
    _log.warning('Could not name species in the app\'s language', error: e);
  }
}
