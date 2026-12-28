import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/text/fuzzy_match.dart' show normalize;
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_country_groups.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_browse_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_pack_pending_message.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/group_count_row.dart';
import 'package:submersion/shared/widgets/scroll_when_short.dart';

/// The lakes section of the site catalogue browser (issue #6219): the lake
/// pack's lakes by country, each opening its lake map and offering its
/// download for offline use.

/// [builder] over the lake pack's lakes, or what stands in for them: a
/// note while the pack is on its way, a retry when it could not be
/// reached, and "no lake data" when it holds no lake.
///
/// Each note scrolls where the room is too short for it (a phone held
/// sideways, large text), so its words and its retry can still be reached.
class _LakePackGate extends ConsumerWidget {
  const _LakePackGate({required this.builder});

  final Widget Function(BuildContext context, List<LakeWater> waters) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final manifest = ref.watch(lakeScreenManifestProvider);
    // The list stays while the background check reloads it.
    if (manifest.hasValue) {
      final waters = manifest.value?.waters ?? const <LakeWater>[];
      return waters.isEmpty
          ? ScrollWhenShort(
              child: LakeMapMessage(text: l10n.lakeMap_error_noPack),
            )
          : builder(context, waters);
    }
    if (manifest.isLoading) {
      // The list waits for the lake pack on a first start (issue #6036).
      return const ScrollWhenShort(
        child: LakePackPendingMessage(
          // A failed load shows as this section's own error, with its retry.
          offerRetry: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return ScrollWhenShort(
      child: LakeMapMessage(
        text: l10n.lakeMap_error_load,
        onRetry: () => ref.invalidate(lakeScreenManifestProvider),
      ),
    );
  }
}

/// The countries that have lakes in the lake pack, by name, each with how
/// many it has and how many of them are on the device.
class LakeCatalogueCountries extends ConsumerWidget {
  const LakeCatalogueCountries({super.key, required this.onCountry});

  /// Opens a country's lakes, by its code.
  final ValueChanged<String> onCountry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = Localizations.localeOf(context).languageCode;
    // Watched here, in this widget's own build, not in the gate's.
    final groups = ref.watch(lakeCountryGroupsProvider(language));
    return _LakePackGate(
      builder: (context, _) {
        return ListView.builder(
          itemCount: groups.length,
          itemBuilder: (context, index) => _CountryRow(
            key: ValueKey('lakeCatalogueCountry_${groups[index].code}'),
            group: groups[index],
            onTap: () => onCountry(groups[index].code),
          ),
        );
      },
    );
  }
}

/// A widget of its own, so a download's progress rebuilds no more than
/// the row it changes.
class _CountryRow extends ConsumerWidget {
  const _CountryRow({super.key, required this.group, required this.onTap});

  final LakeCountryGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (:offline, :unfinished) = ref.watch(
      lakeCountryOfflineProvider(group.code),
    );
    final onDevice = [
      if (offline > 0) l10n.lakeMap_offline_savedCount(offline),
      if (unfinished > 0) l10n.lakeMap_offline_unfinishedCount(unfinished),
    ];
    return GroupCountRow(
      flagCode: group.code,
      label: group.name,
      count: group.waters.length,
      summary: onDevice.isEmpty ? null : onDevice.join(' · '),
      onTap: onTap,
    );
  }
}

/// The lakes of one country, by name, with a field that narrows them.
class LakeCatalogueLakes extends ConsumerStatefulWidget {
  const LakeCatalogueLakes({
    super.key,
    required this.country,
    required this.place,
    this.initialWords = '',
    this.onMissing,
  });

  /// The country's code.
  final String country;

  /// The country's name, as the page's title gives it.
  final String place;

  /// The words the list opens narrowed by: the address's.
  final String initialWords;

  /// Called when the lake pack is known and has no lake in [country]: a
  /// hand-typed address, or a country a newer pack dropped.
  final VoidCallback? onMissing;

  @override
  ConsumerState<LakeCatalogueLakes> createState() => _LakeCatalogueLakesState();
}

class _LakeCatalogueLakesState extends ConsumerState<LakeCatalogueLakes> {
  late final _search = TextEditingController(text: widget.initialWords);
  bool _toldMissing = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Whether the page this list is on is the one on top. A page the diver
  /// has gone on from is still built (when the window changes size, say),
  /// and then reads the lake pack as it is now.
  bool get _isOnTop => ModalRoute.of(context)?.isCurrent ?? true;

  /// Tells the host the country has no lake, once.
  ///
  /// Only while the page is on top: the host answers by putting another
  /// page in its place, and the router replaces whichever page is on top,
  /// which under a lake's map would be the map. A covered list waits, and
  /// tells when the diver comes back to it.
  void _tellMissing() {
    if (_toldMissing || !_isOnTop) return;
    _toldMissing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_isOnTop) {
        // Covered in the frame between: try again when it is back on top.
        setState(() => _toldMissing = false);
        return;
      }
      widget.onMissing?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final language = Localizations.localeOf(context).languageCode;
    // Read here, in this widget's own build, so that coming back on top
    // builds it again: a country found missing while covered is told then.
    final onTop = _isOnTop;
    // Watched here, in this widget's own build, not in the gate's.
    final group = ref
        .watch(lakeCountryGroupsProvider(language))
        .where((group) => group.code == widget.country)
        .firstOrNull;
    return _LakePackGate(
      builder: (context, _) {
        if (group == null) {
          if (onTop) _tellMissing();
          return const SizedBox.shrink();
        }
        final needle = normalize(_search.text);
        final waters = needle.isEmpty
            ? group.waters
            : [
                for (final water in group.waters)
                  if (normalize(water.name).contains(needle)) water,
              ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                Spacing.s8,
                Spacing.s16,
                Spacing.s8,
              ),
              child: TextField(
                key: const ValueKey('lakeCatalogueNarrow'),
                controller: _search,
                decoration: InputDecoration(
                  hintText: l10n.siteCatalogue_searchIn(widget.place),
                  prefixIcon: const Icon(Icons.search),
                ),
                // The lakes are in memory: narrowed as the diver types.
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: waters.isEmpty
                  ? ScrollWhenShort(
                      child: LakeMapMessage(
                        text: l10n.siteCatalogue_noMatch(_search.text.trim()),
                      ),
                    )
                  : ListView.builder(
                      itemCount: waters.length,
                      itemBuilder: (context, index) => LakeCatalogueLakeRow(
                        key: ValueKey('lakeCatalogueLake_${waters[index].id}'),
                        water: waters[index],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// One lake in the browser: it opens its lake map, says how many of the
/// diver's sites lie in it, and carries its offline download.
///
/// On a device that cannot draw the lake map the row opens nothing: it is
/// there for the download, which still serves the 3D seascape and the
/// depth contours.
class LakeCatalogueLakeRow extends ConsumerWidget {
  const LakeCatalogueLakeRow({
    super.key,
    required this.water,
    this.knownOnly = false,
  });

  final LakeWater water;

  /// Whether the row starts no check of the published lake pack
  /// (`LakeOfflineTile.knownOnly`): set where the diver has not asked for
  /// the lakes, in a search of the whole site catalogue.
  final bool knownOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(
      lakeSiteCountsProvider.select((counts) => counts.value?[water.id] ?? 0),
    );
    return LakeOfflineTile(
      water: water,
      knownOnly: knownOnly,
      note: sites > 0 ? context.l10n.siteCatalogue_lake_yourSites(sites) : null,
      onTap: ref.watch(lakeMapUsableProvider)
          ? () => context.push('/sites/lakes/${water.id}')
          : null,
    );
  }
}
