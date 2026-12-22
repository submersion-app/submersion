import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/shared/widgets/sheet_messenger_scope.dart';
import 'package:submersion/core/query/domain/query_node.dart' show QueryNode;
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_log/presentation/widgets/searchable_filter_dropdown.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/utils/location_options.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_filter_range_section.dart';
import 'package:submersion/features/dive_sites/query/site_filter_query.dart';
import 'package:submersion/features/dive_sites/query/site_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/query_sheet_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_sites/presentation/site_difficulty_display.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/features/site_types/presentation/site_type_display.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/shared/widgets/all_filter_chip.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/features/shared_library/presentation/providers/shared_library_providers.dart';

/// Bottom sheet for filtering dive sites.
///
/// Uses local state to allow preview before applying.
/// Filters are applied when "Apply Filters" is tapped.
class SiteFilterSheet extends ConsumerStatefulWidget {
  final WidgetRef ref;

  const SiteFilterSheet({super.key, required this.ref});

  @override
  ConsumerState<SiteFilterSheet> createState() => _SiteFilterSheetState();
}

class _SiteFilterSheetState extends ConsumerState<SiteFilterSheet> {
  // Local state mirrors SiteFilterState fields
  String? _country;
  String? _region;
  SiteDifficulty? _difficulty;
  String? _libraryId;
  double? _minDepth;
  double? _maxDepth;
  double? _minAltitude;
  double? _maxAltitude;
  double? _minRating;
  bool? _hasCoordinates;
  bool? _hasDives;
  Set<String> _siteTypeIds = {};
  Set<String> _tagIds = {};

  /// The advanced part (#2365): typed, built or applied from a saved query.
  QueryNode? _query;

  // Controllers for text fields
  late TextEditingController _minDepthController;
  late TextEditingController _maxDepthController;
  late TextEditingController _minAltitudeController;
  late TextEditingController _maxAltitudeController;

  @override
  void initState() {
    super.initState();
    // Initialize from current filter state
    final filter = widget.ref.read(siteFilterProvider);
    _country = filter.country;
    _region = filter.region;
    _difficulty = filter.difficulty;
    _libraryId = filter.libraryId;
    _minDepth = filter.minDepth;
    _maxDepth = filter.maxDepth;
    _minAltitude = filter.minAltitude;
    _maxAltitude = filter.maxAltitude;
    _minRating = filter.minRating;
    _hasCoordinates = filter.hasCoordinates;
    _hasDives = filter.hasDives;
    _siteTypeIds = {...filter.siteTypeIds};
    _tagIds = {...filter.tagIds};
    _query = filter.query;

    // Depth and altitude bounds are held in meters, matching the stored
    // values they are compared against, but the diver reads and edits each
    // in its own unit (they can differ, #5783).
    final units = UnitFormatter(widget.ref.read(settingsProvider));
    _minDepthController = TextEditingController(
      text: _inputText(_minDepth, units.convertDepth),
    );
    _maxDepthController = TextEditingController(
      text: _inputText(_maxDepth, units.convertDepth),
    );
    _minAltitudeController = TextEditingController(
      text: _inputText(_minAltitude, units.convertAltitude),
    );
    _maxAltitudeController = TextEditingController(
      text: _inputText(_maxAltitude, units.convertAltitude),
    );
  }

  @override
  void dispose() {
    _minDepthController.dispose();
    _maxDepthController.dispose();
    _minAltitudeController.dispose();
    _maxAltitudeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          // Transparent Material so the ListTiles inside paint their ink and
          // background above this decorated container (Flutter 3.44 asserts on
          // a ListTile whose nearest decorated ancestor precedes its Material).
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                // Handle bar
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                // Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        context.l10n.diveSites_filter_title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      TextButton(
                        onPressed: _clearAll,
                        child: Text(context.l10n.diveSites_filter_clearAll),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                // Filter content
                Expanded(
                  child: SheetMessengerScope(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.all(16),
                      children: [
                        QuerySheetSection(
                          subject: QuerySubject.sites,
                          root: siteQueryEntity,
                          value: _query,
                          onChanged: (node) => setState(() => _query = node),
                          saveNode: _draft().toQuery(),
                          onLoad: _loadSaved,
                        ),
                        const SizedBox(height: 24),
                        _buildLocationSection(),
                        const SizedBox(height: 24),
                        _buildDifficultySection(),
                        const SizedBox(height: 24),
                        _buildSiteTypeSection(),
                        _buildTagSection(),
                        _buildLibrarySection(),
                        _buildDepthSection(),
                        const SizedBox(height: 24),
                        _buildAltitudeSection(),
                        const SizedBox(height: 24),
                        _buildRatingSection(),
                        const SizedBox(height: 24),
                        _buildOptionsSection(),
                        const SizedBox(height: 80), // Space for buttons
                      ],
                    ),
                  ),
                ),
                // Bottom buttons
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    boxShadow: [
                      BoxShadow(
                        color: colorScheme.shadow.withValues(alpha: 0.1),
                        blurRadius: 4,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(context.l10n.diveSites_filter_cancel),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: FilledButton(
                          onPressed: _applyFilters,
                          child: Text(context.l10n.diveSites_filter_apply),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Brings a filter value held from before into line with the [options] the
  /// dropdown now offers, through [assign].
  ///
  /// A value the free-text field this replaces left behind can differ from
  /// its canonical option in case or whitespace only - " egypt " selects the
  /// same sites as "Egypt" ([locationDedupKey]), so it is adopted under the
  /// offered spelling rather than discarded.
  ///
  /// A value no option matches at all is genuinely stale: the site that won
  /// the dedup tie-break was renamed or deleted between sessions, or (for
  /// region) the currently selected country does not have it. That is
  /// cleared, since otherwise the field silently falls back to showing
  /// "All ..." while the stale value is still held and would be reapplied
  /// verbatim on the next Apply.
  ///
  /// Deferred to after this frame since build() must not call setState
  /// synchronously.
  void _reconcileWithOptions(
    String? value,
    List<String> options,
    ValueChanged<String?> assign,
  ) {
    if (value == null || options.contains(value)) return;
    final key = locationDedupKey(value);
    String? canonical;
    for (final option in options) {
      if (locationDedupKey(option) == key) {
        canonical = option;
        break;
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => assign(canonical));
    });
  }

  Widget _buildLocationSection() {
    // The sheet's own ref, not widget.ref: the launching page's ref belongs
    // to a different element, so a watch registered on it rebuilds that page
    // while this sheet - built separately, in its own modal route - stays on
    // the loading indicators when sitesProvider resolves.
    final countryOptions = ref.watch(siteCountryOptionsProvider);
    final regionOptions = ref.watch(siteRegionOptionsProvider(_country));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveSites_filter_section_location,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        countryOptions.when(
          data: (countries) {
            _reconcileWithOptions(
              _country,
              countries,
              (value) => _country = value,
            );
            return SearchableFilterDropdown<String>(
              value: _country,
              allOptionLabel: context.l10n.diveSites_filter_allCountries,
              searchHintText: context.l10n.diveSites_filter_searchCountriesHint,
              labelText: context.l10n.diveSites_filter_country_label,
              icon: Icons.public,
              options: [
                for (final country in countries)
                  FilterDropdownOption(value: country, label: country),
              ],
              onChanged: (value) {
                setState(() {
                  _country = value;
                  // A country change can narrow the region list (issue
                  // #1373's cascading dropdown); drop a region the new
                  // country's sites don't have, so the state never holds a
                  // filter the visible list no longer offers. Read (not
                  // watch) the new country's regions directly - regionOptions
                  // above is still built from the country before this
                  // change.
                  final regionsForNewCountry =
                      ref.read(siteRegionOptionsProvider(value)).value ??
                      const [];
                  if (_region != null &&
                      !regionsForNewCountry.contains(_region)) {
                    _region = null;
                  }
                });
              },
            );
          },
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => const SizedBox.shrink(),
        ),
        const SizedBox(height: 12),
        regionOptions.when(
          data: (regions) {
            _reconcileWithOptions(_region, regions, (value) => _region = value);
            return SearchableFilterDropdown<String>(
              value: _region,
              allOptionLabel: context.l10n.diveSites_filter_allRegions,
              searchHintText: context.l10n.diveSites_filter_searchRegionsHint,
              labelText: context.l10n.diveSites_filter_region_label,
              icon: Icons.place,
              options: [
                for (final region in regions)
                  FilterDropdownOption(value: region, label: region),
              ],
              onChanged: (value) {
                setState(() => _region = value);
              },
            );
          },
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildDifficultySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveSites_filter_section_difficulty,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              label: Text(context.l10n.diveSites_filter_difficulty_any),
              selected: _difficulty == null,
              onSelected: (selected) {
                if (selected) {
                  setState(() => _difficulty = null);
                }
              },
            ),
            ...SiteDifficulty.values.map((difficulty) {
              return FilterChip(
                label: Text(difficulty.localizedName(context.l10n)),
                selected: _difficulty == difficulty,
                onSelected: (selected) {
                  setState(() {
                    _difficulty = selected ? difficulty : null;
                  });
                },
              );
            }),
          ],
        ),
      ],
    );
  }

  /// Render a meters-valued bound as whole units of the diver's unit, read
  /// through [convert].
  String _inputText(double? meters, double Function(double) convert) {
    if (meters == null) return '';
    return formatDecimalForInput(convert(meters).roundToDouble());
  }

  /// Convert a value the diver typed in their own unit back to the meters the
  /// filter compares against, through [toMeters]. Blank clears the bound;
  /// unreadable text keeps [previous] while the field shows its error
  /// (#1900).
  static double? _inputToMeters(
    NumberRead read,
    double? previous,
    double Function(double) toMeters,
  ) => switch (read) {
    NumberValue(:final value) => toMeters(value),
    NumberBlank() => null,
    NumberInvalid() => previous,
  };

  /// Personal sites or one shared site library (issue #2567). Hidden while no
  /// library is connected, since every site is personal then.
  Widget _buildLibrarySection() {
    // The active profile's libraries only: another profile's library would
    // filter to nothing, as its sites are not visible here.
    final mine = {
      for (final m
          in ref.watch(currentMembershipsProvider).valueOrNull ?? const [])
        m.libraryId,
    };
    final libraries = [
      for (final l
          in ref.watch(sharedLibrariesProvider).valueOrNull ?? const [])
        if (mine.contains(l.id)) l,
    ];
    if (libraries.isEmpty) return const SizedBox.shrink();
    // Its own bottom padding, like the tag section, so an absent section
    // leaves no gap.
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.sharedLibrary_filter_library,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: Text(context.l10n.diveSites_filter_difficulty_any),
                selected: _libraryId == null,
                onSelected: (selected) {
                  if (selected) setState(() => _libraryId = null);
                },
              ),
              FilterChip(
                label: Text(context.l10n.sharedLibrary_filter_personal),
                selected: _libraryId == SiteFilterState.personalLibrary,
                onSelected: (selected) => setState(
                  () => _libraryId = selected
                      ? SiteFilterState.personalLibrary
                      : null,
                ),
              ),
              for (final library in libraries)
                FilterChip(
                  label: Text(library.name),
                  selected: _libraryId == library.id,
                  onSelected: (selected) =>
                      setState(() => _libraryId = selected ? library.id : null),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDepthSection() {
    final units = ref.watch(unitFormatterProvider);
    return SiteFilterRangeSection(
      keyPrefix: 'site-filter-depth',
      title: context.l10n.diveSites_filter_section_depthRange,
      suffix: units.depthSymbol,
      min: _minDepthController,
      max: _maxDepthController,
      onMin: (read) => setState(
        () => _minDepth = _inputToMeters(read, _minDepth, units.depthToMeters),
      ),
      onMax: (read) => setState(
        () => _maxDepth = _inputToMeters(read, _maxDepth, units.depthToMeters),
      ),
    );
  }

  /// Altitude in the diver's altitude unit (#5783); below sea level is a
  /// negative bound (the Dead Sea).
  Widget _buildAltitudeSection() {
    final units = ref.watch(unitFormatterProvider);
    return SiteFilterRangeSection(
      keyPrefix: 'site-filter-altitude',
      title: context.l10n.diveSites_filter_section_altitudeRange,
      suffix: units.altitudeSymbol,
      min: _minAltitudeController,
      max: _maxAltitudeController,
      allowNegative: true,
      onMin: (read) => setState(
        () => _minAltitude = _inputToMeters(
          read,
          _minAltitude,
          units.altitudeToMeters,
        ),
      ),
      onMax: (read) => setState(
        () => _maxAltitude = _inputToMeters(
          read,
          _maxAltitude,
          units.altitudeToMeters,
        ),
      ),
    );
  }

  Widget _buildRatingSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveSites_filter_section_minRating,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (int i = 1; i <= 5; i++)
              IconButton(
                icon: Icon(
                  i <= (_minRating ?? 0) ? Icons.star : Icons.star_border,
                  color: Colors.amber.shade600,
                ),
                tooltip: context.l10n.diveSites_edit_rating_starTooltip(i),
                onPressed: () {
                  setState(() {
                    // Tapping the same star clears the filter
                    if (_minRating == i.toDouble()) {
                      _minRating = null;
                    } else {
                      _minRating = i.toDouble();
                    }
                  });
                },
              ),
            const SizedBox(width: 8),
            if (_minRating != null)
              Text(
                context.l10n.diveSites_filter_rating_starsPlus(
                  _minRating!.toInt(),
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildOptionsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveSites_filter_section_options,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          title: Text(
            context.l10n.diveSites_filter_option_hasCoordinates_title,
          ),
          subtitle: Text(
            context.l10n.diveSites_filter_option_hasCoordinates_subtitle,
          ),
          value: _hasCoordinates == true,
          onChanged: (value) {
            setState(() {
              _hasCoordinates = value ? true : null;
            });
          },
        ),
        SwitchListTile(
          title: Text(context.l10n.diveSites_filter_option_hasDives_title),
          subtitle: Text(
            context.l10n.diveSites_filter_option_hasDives_subtitle,
          ),
          value: _hasDives == true,
          onChanged: (value) {
            setState(() {
              _hasDives = value ? true : null;
            });
          },
        ),
      ],
    );
  }

  /// A saved search is the whole search (#2989, spec 5.4): it may carry
  /// any of the sheet's axes, so the controls clear rather than be ANDed
  /// with it.
  void _loadSaved(QueryNode? node) {
    _clearAll();
    setState(() => _query = node);
  }

  void _clearAll() {
    setState(() {
      _country = null;
      _region = null;
      _difficulty = null;
      _libraryId = null;
      _minDepth = null;
      _maxDepth = null;
      _minAltitude = null;
      _maxAltitude = null;
      _minRating = null;
      _hasCoordinates = null;
      _hasDives = null;
      _siteTypeIds = {};
      _tagIds = {};
      _query = null;

      _minDepthController.clear();
      _maxDepthController.clear();
      _minAltitudeController.clear();
      _maxAltitudeController.clear();
    });
  }

  /// The filter as the sheet shows it: what Apply writes and Save stores.
  SiteFilterState _draft() => SiteFilterState(
    country: _country,
    region: _region,
    difficulty: _difficulty,
    libraryId: _libraryId,
    minDepth: _minDepth,
    maxDepth: _maxDepth,
    minAltitude: _minAltitude,
    maxAltitude: _maxAltitude,
    minRating: _minRating,
    hasCoordinates: _hasCoordinates,
    hasDives: _hasDives,
    siteTypeIds: _siteTypeIds,
    tagIds: _tagIds,
    query: _query,
  );

  void _applyFilters() {
    widget.ref.read(siteFilterProvider.notifier).state = _draft();
    Navigator.of(context).pop();
  }

  /// Site type chips (issue #1765). Any chosen type matches. Renders nothing
  /// until the types load, and leaves its own trailing gap.
  Widget _buildSiteTypeSection() {
    final types = ref.watch(siteTypesProvider).value ?? const [];
    // A held type that has since gone still needs the row, so All can clear
    // it.
    if (types.isEmpty && _siteTypeIds.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.diveSites_filter_section_siteTypes,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AllFilterChip(
                key: const ValueKey('site_filter_type_all'),
                selected: _siteTypeIds.isEmpty,
                onClear: () => setState(() => _siteTypeIds = {}),
              ),
              for (final type in types)
                FilterChip(
                  label: Text(type.localizedName(context.l10n)),
                  selected: _siteTypeIds.contains(type.id),
                  onSelected: (selected) => setState(() {
                    _siteTypeIds = {..._siteTypeIds};
                    if (selected) {
                      _siteTypeIds.add(type.id);
                    } else {
                      _siteTypeIds.remove(type.id);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Site tag chips (issue #1765): only tags offered on sites. Any chosen
  /// tag matches. Hidden when there are none.
  Widget _buildTagSection() {
    final tags = (ref.watch(tagsProvider).value ?? const <Tag>[])
        .where((t) => t.appliesTo(TagScope.sites))
        .toList();
    // A held tag that has since gone still needs the row, so All can clear it.
    if (tags.isEmpty && _tagIds.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.diveSites_filter_section_tags,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AllFilterChip(
                key: const ValueKey('site_filter_tag_all'),
                selected: _tagIds.isEmpty,
                onClear: () => setState(() => _tagIds = {}),
              ),
              for (final tag in tags)
                FilterChip(
                  avatar: CircleAvatar(backgroundColor: tag.color, radius: 6),
                  label: Text(tag.name),
                  selected: _tagIds.contains(tag.id),
                  onSelected: (selected) => setState(() {
                    _tagIds = {..._tagIds};
                    if (selected) {
                      _tagIds.add(tag.id);
                    } else {
                      _tagIds.remove(tag.id);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
