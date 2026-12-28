import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/group_count_row.dart';

/// How long the diver must stop typing before a list is narrowed.
const _typingPause = Duration(milliseconds: 250);

/// A country of a section, or one of its regions: the regions when the
/// country has enough records to be worth dividing, else its records.
/// Search words in the address always ask for records: a country that
/// would list its regions lists its matching records instead, from all of
/// them.
///
/// An address naming a country or a region the catalogue does not hold
/// (a hand-typed one, or one a newer catalogue dropped) is replaced by the
/// level above it.
class CatalogueCountryLevel extends ConsumerStatefulWidget {
  const CatalogueCountryLevel({
    super.key,
    required this.address,
    required this.kind,
    required this.place,
    required this.onOpen,
    this.selectedId,
  });

  /// Names a country, and perhaps a region.
  final SiteCatalogueAddress address;
  final CatalogueKind kind;

  /// The name of what is listed, as the page's title gives it.
  final String place;
  final CatalogueRecordOpener onOpen;

  /// The record a wide window shows beside the list.
  final String? selectedId;

  @override
  ConsumerState<CatalogueCountryLevel> createState() =>
      _CatalogueCountryLevelState();
}

class _CatalogueCountryLevelState extends ConsumerState<CatalogueCountryLevel> {
  bool _leaving = false;

  /// Whether this page is the one on top. A page the diver has gone on
  /// from is still built (when the window changes size, say), and then
  /// reads what the catalogue holds now.
  bool get _isOnTop => ModalRoute.of(context)?.isCurrent ?? true;

  /// Puts the level above in this page's place.
  ///
  /// Only while this page is on top: the router replaces whichever page
  /// is, and the diver's own site, or a record's page, opened from here is
  /// not this page's to replace. A covered page waits, and leaves when the
  /// diver comes back to it.
  void _showParent() {
    if (_leaving || !_isOnTop) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_isOnTop) {
        // Covered in the frame between: try again when it is back on top.
        setState(() => _leaving = false);
        return;
      }
      context.replace(widget.address.parent.location);
    });
  }

  @override
  Widget build(BuildContext context) {
    final address = widget.address;
    final country = address.country!;
    final read = ref.watch(
      catalogueRegionsProvider((kind: widget.kind, country: country)),
    );
    final regions = read.value;
    if (regions == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // While the bundled catalogue is being imported a country or a region
    // may only not be there yet. Nor is it known to be missing while the
    // read is under way: when an import lands, the read made again still
    // holds its old answer, and the import is no longer running.
    final settled =
        !read.isLoading && !ref.watch(siteCatalogueImportingProvider);
    if (regions.isEmpty) {
      if (settled) _showParent();
      return const Center(child: CircularProgressIndicator());
    }

    final total = regions.fold(0, (sum, region) => sum + region.count);
    final region = address.region;
    if (region != null) {
      final held = regions.any((r) => (r.region ?? kCatalogueOther) == region);
      if (!held) {
        if (settled) _showParent();
        return const Center(child: CircularProgressIndicator());
      }
    } else if (address.words.trim().isEmpty &&
        catalogueShowsRegions(total, regions)) {
      // With words in the address the regions are passed over: a list of
      // regions has nothing they could narrow.
      return _RegionList(address: address, regions: regions, total: total);
    }
    return CatalogueRecordLevel(
      scope: CatalogueBrowseScope(
        kind: widget.kind,
        country: country,
        region: region,
      ),
      section: address.section,
      place: widget.place,
      initialWords: address.words,
      onOpen: widget.onOpen,
      selectedId: widget.selectedId,
    );
  }
}

class _RegionList extends StatelessWidget {
  const _RegionList({
    required this.address,
    required this.regions,
    required this.total,
  });

  final SiteCatalogueAddress address;
  final List<CatalogueRegionCount> regions;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CatalogueCountLine(section: address.section, count: total),
        Expanded(
          child: ListView.builder(
            itemCount: regions.length,
            itemBuilder: (context, index) {
              final region = regions[index];
              final name = region.region ?? kCatalogueOther;
              return GroupCountRow(
                key: ValueKey('catalogueRegion_$name'),
                showsFlags: false,
                label: region.region ?? context.l10n.siteCatalogue_other,
                count: region.count,
                onTap: () =>
                    context.push(address.copyWith(region: name).location),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The records of a country or a region, by name, with a field that
/// narrows them. Rows are built as they scroll into view: a region can
/// hold thousands.
class CatalogueRecordLevel extends ConsumerStatefulWidget {
  const CatalogueRecordLevel({
    super.key,
    required this.scope,
    required this.section,
    required this.place,
    required this.onOpen,
    this.initialWords = '',
    this.selectedId,
  });

  final CatalogueBrowseScope scope;
  final CatalogueSection section;
  final String place;

  /// The words the list opens narrowed by: the address's.
  final String initialWords;
  final CatalogueRecordOpener onOpen;
  final String? selectedId;

  @override
  ConsumerState<CatalogueRecordLevel> createState() =>
      _CatalogueRecordLevelState();
}

class _CatalogueRecordLevelState extends ConsumerState<CatalogueRecordLevel> {
  late final _search = TextEditingController(text: widget.initialWords);
  Timer? _pause;

  /// The words the list is narrowed by: what was typed, once typing stops.
  late String _words = widget.initialWords.trim();

  /// The last list read, kept on screen while the next one is read.
  List<CatalogueBrowseRecord>? _shown;

  @override
  void dispose() {
    _pause?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _pause?.cancel();
    _pause = Timer(_typingPause, () {
      if (mounted) setState(() => _words = text.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final read = ref.watch(
      catalogueRecordsProvider((scope: widget.scope, words: _words)),
    );
    if (read.hasValue) _shown = read.value;
    final records = _shown;
    // The list kept on screen is the last one read, which may be for other
    // words: an empty one says nothing about words still being read for.
    final waiting = records == null || (records.isEmpty && read.isLoading);
    final owned = ref.watch(catalogueOwnedRecordsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s16,
            0,
          ),
          child: TextField(
            key: const ValueKey('catalogueNarrow'),
            controller: _search,
            decoration: InputDecoration(
              hintText: l10n.siteCatalogue_searchIn(widget.place),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: _typed,
          ),
        ),
        if (records != null && records.isNotEmpty)
          CatalogueCountLine(section: widget.section, count: records.length),
        Expanded(
          child: waiting
              ? const Center(child: CircularProgressIndicator())
              : records.isEmpty
              // Nothing to say with no words: an empty list, not a search
              // that found nothing.
              ? _words.isEmpty
                    ? const SizedBox.shrink()
                    : CatalogueBrowserMessage(
                        l10n.siteCatalogue_noMatch(_words),
                      )
              : ListView.builder(
                  itemCount: records.length,
                  itemBuilder: (context, index) {
                    final record = records[index];
                    final ownSiteId = owned[record.id];
                    return CatalogueBrowserRecordRow(
                      key: ValueKey('catalogueRecord_${record.id}'),
                      record: record,
                      isMine: ownSiteId != null,
                      selected: record.id == widget.selectedId,
                      onTap: () => widget.onOpen(record, ownSiteId),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
