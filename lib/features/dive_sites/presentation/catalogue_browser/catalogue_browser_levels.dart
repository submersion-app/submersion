import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_top_level.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens a record from a browse list. [ownSiteId] is the diver's site
/// that stands for it, when they have one.
typedef CatalogueRecordOpener =
    void Function(CatalogueBrowseRecord record, String? ownSiteId);

/// How long the diver must stop typing before a list is narrowed.
const _typingPause = Duration(milliseconds: 250);

/// A country of a section, or one of its regions: the regions when the
/// country has enough records to be worth dividing, else its records.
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

  void _showParent() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.replace(widget.address.parent.location);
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
    if (regions.isEmpty) {
      // While the bundled catalogue is being imported the country may only
      // not be there yet.
      if (!ref.watch(siteCatalogueImportingProvider)) _showParent();
      return const Center(child: CircularProgressIndicator());
    }

    final total = regions.fold(0, (sum, region) => sum + region.count);
    final region = address.region;
    if (region != null) {
      final held = regions.any((r) => (r.region ?? kCatalogueOther) == region);
      if (!held) {
        _showParent();
        return const SizedBox.shrink();
      }
    } else if (catalogueShowsRegions(total, regions)) {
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
      onOpen: widget.onOpen,
      selectedId: widget.selectedId,
    );
  }
}

/// A line naming the section and how many records are listed.
class CatalogueCountLine extends StatelessWidget {
  const CatalogueCountLine({
    super.key,
    required this.section,
    required this.count,
  });

  final CatalogueSection section;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(
        l10n.siteCatalogue_sectionCount(
          catalogueSectionLabel(l10n, section),
          localeNumberFormat().format(count),
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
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
              return CatalogueGroupRow(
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
    this.selectedId,
  });

  final CatalogueBrowseScope scope;
  final CatalogueSection section;
  final String place;
  final CatalogueRecordOpener onOpen;
  final String? selectedId;

  @override
  ConsumerState<CatalogueRecordLevel> createState() =>
      _CatalogueRecordLevelState();
}

class _CatalogueRecordLevelState extends ConsumerState<CatalogueRecordLevel> {
  final _search = TextEditingController();
  Timer? _pause;

  /// The words the list is narrowed by: what was typed, once typing stops.
  String _words = '';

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
          child: records == null
              ? const Center(child: CircularProgressIndicator())
              : records.isEmpty
              ? CatalogueBrowserMessage(l10n.siteCatalogue_noMatch(_words))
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

/// A short message in place of a list.
class CatalogueBrowserMessage extends StatelessWidget {
  const CatalogueBrowserMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
