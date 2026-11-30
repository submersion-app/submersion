import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/domain/entities/media_dive_window.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/providers/perdix_resolver_provider.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

final _log = LoggerService.forClass(OverlaySources);

/// Reads what [item] can draw in an export (issue #5143), as the viewer
/// reads it: the dive computer face and the mini profile when the item is
/// on a dive and matched to a moment of its profile, and the species the
/// item's identifications and SAVED tags name (a sitting's held tags are
/// not exported).
typedef OverlaySourcesReader =
    Future<OverlaySources> Function(
      WidgetRef ref,
      MediaItem item,
      AppLocalizations l10n,
    );

Future<OverlaySources> readOverlaySources(
  WidgetRef ref,
  MediaItem item,
  AppLocalizations l10n,
) async {
  final units = ref.read(unitFormatterProvider).settings;
  final diveId = item.diveId;
  final enrichment = item.enrichment;
  var sources = OverlaySources(units: units);

  if (diveId != null && enrichment != null) {
    final dive = await _readOnce(ref, diveProvider(diveId).future);
    final profile = [...?dive?.profile]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final positioned = enrichment.isWithinDiveWindow(
      MediaDiveWindow.profileLengthSeconds(profile),
    );
    if (positioned && profile.isNotEmpty) {
      final resolver = await _readOnce(
        ref,
        perdixResolverProvider(diveId).future,
      );
      sources = OverlaySources(
        units: units,
        faceAt: resolver != null && resolver.isAvailable
            ? resolver.resolve
            : null,
        profile: profile,
        baseElapsedSeconds: enrichment.elapsedSeconds ?? 0,
      );
    }
  }

  if (!marineLifeLabelsShown) return sources;
  final found = item.isVideo
      ? await _readOnce(ref, videoTracksProvider(item.id).future)
      : await _readOnce(ref, photoDetectionsProvider(item.id).future);
  if (found == null || found.isEmpty) return sources;
  final chips =
      await _readOnce(ref, mediaTagChipsProvider(item.id).future) ?? const [];
  final allSpecies =
      await _readOnce(ref, allSpeciesProvider.future) ?? const [];
  final byId = {for (final s in allSpecies) s.id: s};
  final tagged = [
    for (final chip in chips)
      TaggedSpecies(
        speciesId: chip.speciesId,
        scientificName: byId[chip.speciesId]?.scientificName,
      ),
  ];
  return OverlaySources(
    units: units,
    faceAt: sources.faceAt,
    profile: sources.profile,
    baseElapsedSeconds: sources.baseElapsedSeconds,
    species: decisionsAsShown(found, tagged, now: DateTime.now().toUtc()),
    unconfirmedSpeciesIds: {
      for (final chip in chips)
        if (chip.unconfirmed) chip.speciesId,
    },
    speciesNames: {
      for (final chip in chips)
        chip.speciesId: byId[chip.speciesId] == null
            ? chip.storedName
            : localizedSpeciesName(
                l10n,
                chip.speciesId,
                byId[chip.speciesId]!.commonName,
              ),
    },
  );
}

/// Reads an auto-disposing provider's value once, holding a listener so it
/// is not disposed mid-await. Null when it fails: the layer is then left
/// out, as the viewer would not draw it either.
Future<T?> _readOnce<T>(
  WidgetRef ref,
  ProviderListenable<Future<T>> provider,
) async {
  final sub = ref.listenManual(provider, (_, _) {});
  try {
    return await sub.read();
  } on Object catch (e, stackTrace) {
    _log.warning(
      'Reading an export overlay\'s data failed',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  } finally {
    sub.close();
  }
}
