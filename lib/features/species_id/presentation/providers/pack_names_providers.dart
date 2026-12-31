import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart'
    show WidgetsBinding, basicLocaleListResolution;

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/services/pack_species_renamer.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(PackSpeciesRenamer);

/// The app's language as its screens resolve it (review of #5448): the one
/// chosen in settings, or on `system` the platform's preferred languages
/// resolved as MaterialApp resolves them, the whole list rather than the
/// first alone as [l10nForLocaleTag] reads it. A species is named in the
/// language its suggestion was shown in. The list is the binding's, as
/// MaterialApp reads it; [preferred] stands in for it.
AppLocalizations l10nAsShown(String localeTag, {List<Locale>? preferred}) {
  if (localeTag != 'system') return l10nForLocaleTag(localeTag);
  final usable = [
    for (final locale
        in preferred ?? WidgetsBinding.instance.platformDispatcher.locales)
      if (!_genericLanguages.contains(locale.languageCode.trim().toLowerCase()))
        locale,
  ];
  const supported = AppLocalizations.supportedLocales;
  final known = usable.any(
    (locale) => supported.any((s) => s.languageCode == locale.languageCode),
  );
  final resolved = known
      ? basicLocaleListResolution(usable, supported)
      : const Locale('en');
  return lookupAppLocalizations(Locale(resolved.languageCode));
}

/// Platform locales that name no language (some Linux setups report them),
/// which MaterialApp's resolution skips too.
const _genericLanguages = {'', 'c', 'posix'};

/// The pack's names at app start (issue #5448): the once-a-day check for a
/// republished manifest, which brings names a device with the pack lacks,
/// then the rename of species still named in English. Never throws.
Future<void> namePackSpeciesAtLaunch(ProviderContainer container) async {
  if (!marineLifeIdEnabled) return;
  try {
    await container
        .read(speciesPackControllerProvider.notifier)
        .checkInBackground();
    // Joins a pass the check started with the names it brought.
    await container.read(packSpeciesRenameProvider)(join: true);
  } on Object catch (e) {
    // A soft restart disposes the container while launch steps still run.
    _log.debug('Pack names at launch stopped', error: e);
  }
}

/// Runs [renamePackSpeciesIn] for this container: what the pack controller
/// calls once names arrive or a pack is installed, and what launch calls.
/// One pass at a time, so two passes never both read a row in English and
/// write it twice. A call while one runs waits for it and has one more pass
/// run after it, however many ask: the running pass may have read the pack
/// before the names or the pack the call is about arrived. With [join], a
/// call that brings nothing new (launch, after its check) only waits.
/// Tests replace it.
final packSpeciesRenameProvider = Provider<Future<void> Function({bool join})>((
  ref,
) {
  Future<void>? running;
  var again = false;
  Future<void> passes() async {
    try {
      do {
        again = false;
        await renamePackSpeciesIn(ref.container);
      } while (again);
    } finally {
      // Cleared in the same step as the last look at [again], so no call
      // can join a run that has already decided to stop.
      running = null;
    }
  }

  return ({bool join = false}) {
    final run = running;
    if (run == null) return running = passes();
    if (!join) again = true;
    return run;
  };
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
    final language = l10nAsShown(container.read(localeProvider)).localeName;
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
