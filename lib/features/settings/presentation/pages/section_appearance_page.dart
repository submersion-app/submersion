import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/auto_trip_cover_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/card_photo_overlay_slider.dart';
import 'package:submersion/features/settings/presentation/widgets/dive_details_appearance_tiles.dart';
import 'package:submersion/features/settings/presentation/widgets/gradient_preset_picker.dart';
import 'package:submersion/features/settings/presentation/widgets/section_country_flags_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/viewer_fullscreen_mode_tile.dart';
import 'package:submersion/features/dive_log/presentation/widgets/chart_options_display_rows.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_zoom_mode_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/providers/table_details_pane_provider.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// Per-section metadata used to drive the appearance page layout.
class _SectionConfig {
  final String key;
  final List<ListViewMode> viewModes;
  final bool hasCardsSection;
  final bool hasDiveCards;
  final bool hasSiteCards;
  final bool hasDiveProfile;
  final bool hasDiveDetails;
  final bool hasSiteDetails;
  final bool hasEquipmentDetails;
  final bool hasTripDetails;
  final bool hasDiveTableExtras;

  const _SectionConfig({
    required this.key,
    required this.viewModes,
    this.hasCardsSection = false,
    this.hasDiveCards = false,
    this.hasSiteCards = false,
    this.hasDiveProfile = false,
    this.hasDiveDetails = false,
    this.hasSiteDetails = false,
    this.hasEquipmentDetails = false,
    this.hasTripDetails = false,
    this.hasDiveTableExtras = false,
  });
}

const _sectionConfigs = <String, _SectionConfig>{
  'dives': _SectionConfig(
    key: 'dives',
    viewModes: [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.table,
    ],
    hasCardsSection: true,
    hasDiveCards: true,
    hasDiveProfile: true,
    hasDiveDetails: true,
    hasDiveTableExtras: true,
  ),
  'sites': _SectionConfig(
    key: 'sites',
    viewModes: [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.table,
    ],
    hasCardsSection: true,
    hasSiteCards: true,
    hasSiteDetails: true,
  ),
  'buddies': _SectionConfig(
    key: 'buddies',
    viewModes: [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.table,
    ],
  ),
  'trips': _SectionConfig(
    key: 'trips',
    viewModes: [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.table,
    ],
    hasTripDetails: true,
  ),
  'equipment': _SectionConfig(
    key: 'equipment',
    viewModes: [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.table,
    ],
    hasEquipmentDetails: true,
  ),
  'diveCenters': _SectionConfig(
    key: 'diveCenters',
    viewModes: [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.table,
    ],
  ),
  'certifications': _SectionConfig(
    key: 'certifications',
    viewModes: [ListViewMode.detailed, ListViewMode.table],
  ),
  'courses': _SectionConfig(
    key: 'courses',
    viewModes: [ListViewMode.detailed, ListViewMode.table],
  ),
};

/// Page title for a section's appearance page.
///
/// Each section owns a fully formed key instead of a
/// `"<name> Appearance"` concatenation, which does not survive
/// translation.
String _sectionAppearanceTitle(BuildContext context, String key) {
  final l10n = context.l10n;
  return switch (key) {
    'dives' => l10n.settings_appearance_title_dives,
    'sites' => l10n.settings_appearance_title_sites,
    'buddies' => l10n.settings_appearance_title_buddies,
    'trips' => l10n.settings_appearance_title_trips,
    'equipment' => l10n.settings_appearance_title_equipment,
    'diveCenters' => l10n.settings_appearance_title_diveCenters,
    'certifications' => l10n.settings_appearance_title_certifications,
    'courses' => l10n.settings_appearance_title_courses,
    _ => key,
  };
}

/// Title of the default-list-layout row for a section.
String _sectionListViewTitle(BuildContext context, String key) {
  final l10n = context.l10n;
  return switch (key) {
    'dives' => l10n.settings_appearance_listView_dives,
    'sites' => l10n.settings_appearance_listView_sites,
    'buddies' => l10n.settings_appearance_listView_buddies,
    'trips' => l10n.settings_appearance_listView_trips,
    'equipment' => l10n.settings_appearance_listView_equipment,
    'diveCenters' => l10n.settings_appearance_listView_diveCenters,
    'certifications' => l10n.settings_appearance_listView_certifications,
    'courses' => l10n.settings_appearance_listView_courses,
    _ => key,
  };
}

/// Subtitle of the default-list-layout row for a section.
///
/// Fully formed per section: the English original lower-cased the
/// entity name mid-sentence, which is wrong for German nouns and
/// needs a different article or word order in several locales.
String _sectionListViewSubtitle(BuildContext context, String key) {
  final l10n = context.l10n;
  return switch (key) {
    'dives' => l10n.settings_appearance_listView_dives_subtitle,
    'sites' => l10n.settings_appearance_listView_sites_subtitle,
    'buddies' => l10n.settings_appearance_listView_buddies_subtitle,
    'trips' => l10n.settings_appearance_listView_trips_subtitle,
    'equipment' => l10n.settings_appearance_listView_equipment_subtitle,
    'diveCenters' => l10n.settings_appearance_listView_diveCenters_subtitle,
    'certifications' =>
      l10n.settings_appearance_listView_certifications_subtitle,
    'courses' => l10n.settings_appearance_listView_courses_subtitle,
    _ => key,
  };
}

/// Label of the "... List Fields" sub-page row for a section.
String _sectionListFieldsLabel(BuildContext context, String key) {
  final l10n = context.l10n;
  return switch (key) {
    'dives' => l10n.settings_appearance_listFields_dives,
    'sites' => l10n.settings_appearance_listFields_sites,
    'buddies' => l10n.settings_appearance_listFields_buddies,
    'trips' => l10n.settings_appearance_listFields_trips,
    'equipment' => l10n.settings_appearance_listFields_equipment,
    'diveCenters' => l10n.settings_appearance_listFields_diveCenters,
    'certifications' => l10n.settings_appearance_listFields_certifications,
    'courses' => l10n.settings_appearance_listFields_courses,
    _ => key,
  };
}

/// Renders appearance settings for a given app section.
///
/// When [embedded] is true, omits the Scaffold/AppBar for embedding in a
/// desktop detail pane. When [onColumnConfigTap] is provided, calls that
/// instead of navigating to the column config route.
class SectionAppearancePage extends ConsumerWidget {
  final String sectionKey;
  final bool embedded;
  final VoidCallback? onColumnConfigTap;

  const SectionAppearancePage({
    super.key,
    required this.sectionKey,
    this.embedded = false,
    this.onColumnConfigTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = _sectionConfigs[sectionKey];
    if (config == null) {
      return const SizedBox.shrink();
    }

    final body = ListView(
      children: [
        const ViewOnlySettingsNote(),
        // -- List View section --
        _buildSectionHeader(
          context,
          context.l10n.settings_appearance_header_listView,
        ),
        ViewOnlyLock(child: _buildViewModeDropdown(context, ref, config)),
        _buildListFieldsTile(context, config),
        // Each of these sections has its own flags switch (issue #5001).
        if (flagSectionFor(config.key) case final section?)
          ViewOnlyLock(child: SectionCountryFlagsTile(section: section)),

        // -- Cards section (dives / sites only) --
        if (config.hasCardsSection) ...[
          const Divider(),
          _buildSectionHeader(
            context,
            context.l10n.settings_appearance_header_cards,
          ),
          if (config.hasDiveCards) ..._buildDiveCardsSettings(context, ref),
          if (config.hasSiteCards) ..._buildSiteCardsSettings(context, ref),
        ],

        // -- Table Mode section --
        const Divider(),
        _buildSectionHeader(
          context,
          context.l10n.settings_appearance_header_tableMode,
        ),
        ViewOnlyLock(child: _buildDetailsPaneToggle(context, ref, config)),
        if (config.hasDiveTableExtras) ..._buildDiveTableExtras(context, ref),

        // -- Dive Profile section (dives only) --
        if (config.hasDiveProfile) ...[
          const Divider(),
          _buildSectionHeader(
            context,
            context.l10n.settings_appearance_header_diveProfile,
          ),
          ..._buildDiveProfileSettings(context, ref),
        ],

        // -- Dive Details section (dives only) --
        if (config.hasDiveDetails) ...[
          const Divider(),
          _buildSectionHeader(
            context,
            context.l10n.settings_appearance_header_diveDetails,
          ),
          const DiveDetailsAppearanceTiles(),
        ],

        // -- Site Details section (sites only) --
        if (config.hasSiteDetails) ...[
          const Divider(),
          _buildSectionHeader(
            context,
            context.l10n.settings_appearance_header_siteDetails,
          ),
          ..._buildSiteDetailsSettings(context),
        ],

        // -- Equipment Details section (equipment only, issue #4975) --
        if (config.hasEquipmentDetails) ...[
          const Divider(),
          _buildSectionHeader(
            context,
            context.l10n.settings_appearance_header_equipmentDetails,
          ),
          _buildDetailSectionsTile(
            context,
            '/settings/equipment-detail-sections',
          ),
        ],

        // -- Trip Details section (trips only, issue #6062) --
        if (config.hasTripDetails) ...[
          const Divider(),
          _buildSectionHeader(
            context,
            context.l10n.settings_appearance_header_tripDetails,
          ),
          const ViewOnlyLock(child: AutoTripCoverTile()),
        ],

        const SizedBox(height: 32),
      ],
    );

    if (embedded) {
      return Material(child: body);
    }

    return Scaffold(
      appBar: AppBar(title: Text(_sectionAppearanceTitle(context, config.key))),
      body: body,
    );
  }

  // ---------------------------------------------------------------------------
  // Section header
  // ---------------------------------------------------------------------------

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // List View section
  // ---------------------------------------------------------------------------

  Widget _buildViewModeDropdown(
    BuildContext context,
    WidgetRef ref,
    _SectionConfig config,
  ) {
    final currentMode = _getCurrentViewMode(ref, config.key);

    return ListTile(
      leading: const Icon(Icons.view_list),
      title: LabelWithControl(
        label: Text(_sectionListViewTitle(context, config.key)),
        control: DropdownButton<ListViewMode>(
          value: currentMode,
          underline: const SizedBox(),
          onChanged: (value) {
            if (value != null) {
              _setViewMode(ref, config.key, value);
            }
          },
          items: config.viewModes.map((mode) {
            return DropdownMenuItem(
              value: mode,
              child: Text(_getViewModeDisplayName(context, mode)),
            );
          }).toList(),
        ),
      ),
      subtitle: Text(_sectionListViewSubtitle(context, config.key)),
    );
  }

  Widget _buildListFieldsTile(BuildContext context, _SectionConfig config) {
    return ListTile(
      leading: const Icon(Icons.view_column),
      title: Text(_sectionListFieldsLabel(context, config.key)),
      subtitle: Text(context.l10n.settings_appearance_listFields_subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        if (onColumnConfigTap != null) {
          onColumnConfigTap!();
        } else {
          context.push(
            '/settings/appearance/column-config?section=${config.key}',
          );
        }
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Cards section
  // ---------------------------------------------------------------------------

  List<Widget> _buildDiveCardsSettings(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          cardColorAttribute: s.cardColorAttribute,
          cardColorGradientPreset: s.cardColorGradientPreset,
          cardColorGradientStart: s.cardColorGradientStart,
          cardColorGradientEnd: s.cardColorGradientEnd,
          showMapBackgroundOnDiveCards: s.showMapBackgroundOnDiveCards,
          showPhotoBackgroundOnDiveCards: s.showPhotoBackgroundOnDiveCards,
          cardPhotoOverlayDark: s.cardPhotoOverlayDark,
          cardPhotoOverlayLight: s.cardPhotoOverlayLight,
        ),
      ),
    );

    return [
      ViewOnlyLock(
        child: ListTile(
          leading: const Icon(Icons.palette),
          title: LabelWithControl(
            label: Text(context.l10n.settings_appearance_cardColorAttribute),
            control: DropdownButton<CardColorAttribute>(
              value: settings.cardColorAttribute,
              underline: const SizedBox(),
              onChanged: (value) {
                if (value != null) {
                  ref
                      .read(settingsProvider.notifier)
                      .setCardColorAttribute(value);
                }
              },
              items: CardColorAttribute.values.map((attr) {
                return DropdownMenuItem(
                  value: attr,
                  child: Text(_getAttributeDisplayName(context, attr)),
                );
              }).toList(),
            ),
          ),
          subtitle: Text(
            context.l10n.settings_appearance_cardColorAttribute_subtitle,
          ),
        ),
      ),
      if (settings.cardColorAttribute != CardColorAttribute.none)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: ViewOnlyLock(
            child: GradientPresetPicker(
              selectedPreset: settings.cardColorGradientPreset,
              customStart: settings.cardColorGradientStart,
              customEnd: settings.cardColorGradientEnd,
              onPresetSelected: (preset) {
                ref
                    .read(settingsProvider.notifier)
                    .setCardColorGradientPreset(preset);
              },
              onCustomSelected: (start, end) {
                ref
                    .read(settingsProvider.notifier)
                    .setCardColorGradientCustom(start, end);
              },
            ),
          ),
        ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_mapBackgroundDiveCards),
          subtitle: Text(
            context
                .l10n
                .settings_appearance_mapBackgroundDiveCards_subtitleWithNote,
          ),
          secondary: const Icon(Icons.map),
          value: settings.showMapBackgroundOnDiveCards,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setShowMapBackgroundOnDiveCards(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(
            context.l10n.settings_appearance_photoBackgroundDiveCards,
          ),
          subtitle: Text(
            context.l10n.settings_appearance_photoBackgroundDiveCards_subtitle,
          ),
          secondary: const Icon(Icons.photo),
          value: settings.showPhotoBackgroundOnDiveCards,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setShowPhotoBackgroundOnDiveCards(value);
          },
        ),
      ),
      if (settings.showPhotoBackgroundOnDiveCards) ...[
        ViewOnlyLock(
          child: CardPhotoOverlaySlider(
            key: const ValueKey('card_photo_overlay_dark'),
            icon: Icons.dark_mode_outlined,
            label: context.l10n.settings_appearance_photoOverlayDark,
            value: settings.cardPhotoOverlayDark,
            onChanged: (value) => ref
                .read(settingsProvider.notifier)
                .setCardPhotoOverlayDark(value),
          ),
        ),
        ViewOnlyLock(
          child: CardPhotoOverlaySlider(
            key: const ValueKey('card_photo_overlay_light'),
            icon: Icons.light_mode_outlined,
            label: context.l10n.settings_appearance_photoOverlayLight,
            value: settings.cardPhotoOverlayLight,
            onChanged: (value) => ref
                .read(settingsProvider.notifier)
                .setCardPhotoOverlayLight(value),
            hint: context.l10n.settings_appearance_photoOverlay_subtitle,
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildSiteCardsSettings(BuildContext context, WidgetRef ref) {
    final showMapBackgroundOnSiteCards = ref.watch(
      settingsProvider.select((s) => s.showMapBackgroundOnSiteCards),
    );

    return [
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_mapBackgroundSiteCards),
          subtitle: Text(
            context
                .l10n
                .settings_appearance_mapBackgroundSiteCards_subtitleWithNote,
          ),
          secondary: const Icon(Icons.map),
          value: showMapBackgroundOnSiteCards,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setShowMapBackgroundOnSiteCards(value);
          },
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Table Mode section
  // ---------------------------------------------------------------------------

  Widget _buildDetailsPaneToggle(
    BuildContext context,
    WidgetRef ref,
    _SectionConfig config,
  ) {
    final showDetailsPane = ref.watch(tableDetailsPaneProvider(config.key));

    return SwitchListTile(
      title: Text(context.l10n.settings_appearance_showDetailsPane),
      subtitle: Text(context.l10n.settings_appearance_showDetailsPane_subtitle),
      secondary: const Icon(Icons.vertical_split),
      value: showDetailsPane,
      onChanged: (value) {
        ref.read(tableDetailsPaneProvider(config.key).notifier).state = value;
        ref
            .read(settingsProvider.notifier)
            .setShowDetailsPaneForSection(config.key, value);
      },
    );
  }

  List<Widget> _buildDiveTableExtras(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          showProfilePanelInTableView: s.showProfilePanelInTableView,
          showDataSourceBadges: s.showDataSourceBadges,
        ),
      ),
    );

    return [
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_showProfilePanel),
          subtitle: Text(
            context.l10n.settings_appearance_showProfilePanel_subtitle,
          ),
          secondary: const Icon(Icons.area_chart),
          value: settings.showProfilePanelInTableView,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setShowProfilePanelInTableView(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_showDataSourceBadges),
          subtitle: Text(
            context.l10n.settings_appearance_showDataSourceBadges_subtitle,
          ),
          secondary: const Icon(Icons.label_outline),
          value: settings.showDataSourceBadges,
          onChanged: (value) {
            ref.read(settingsProvider.notifier).setShowDataSourceBadges(value);
          },
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Dive Profile section
  // ---------------------------------------------------------------------------

  List<Widget> _buildDiveProfileSettings(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return [
      ViewOnlyLock(
        child: ListTile(
          leading: const Icon(Icons.show_chart),
          title: LabelWithControl(
            label: Text(context.l10n.settings_appearance_rightYAxisMetric),
            control: DropdownButton<ProfileRightAxisMetric>(
              value: settings.defaultRightAxisMetric,
              underline: const SizedBox(),
              onChanged: (value) {
                if (value != null) {
                  ref
                      .read(settingsProvider.notifier)
                      .setDefaultRightAxisMetric(value);
                }
              },
              items: ProfileRightAxisMetric.values.map((metric) {
                return DropdownMenuItem(
                  value: metric,
                  child: Text(_getMetricDisplayName(context, metric)),
                );
              }).toList(),
            ),
          ),
          subtitle: Text(
            context.l10n.settings_appearance_rightYAxisMetric_subtitle,
          ),
        ),
      ),
      // The Zoom choice (issue #5069): what zooming the profile scales,
      // stored as the viewport flag and the Time only flag together. The
      // value is the subtitle, not a dropdown, so a long choice wraps at
      // phone width instead of overflowing.
      ViewOnlyLock(
        child: Builder(
          builder: (rowContext) => ListTile(
            key: const ValueKey('settings-profile-zoom'),
            leading: const Icon(Icons.height),
            title: Text(context.l10n.settings_appearance_profileZoom),
            subtitle: Text(
              profileZoomModeLabel(context.l10n, settings.profileZoomMode),
            ),
            trailing: const Icon(Icons.arrow_drop_down),
            onTap: () async {
              final picked = await showProfileZoomModeMenu(
                rowContext,
                current: settings.profileZoomMode,
              );
              if (picked != null) {
                await ref
                    .read(settingsProvider.notifier)
                    .setProfileZoomMode(picked);
              }
            },
          ),
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_maxDepthMarker),
          subtitle: Text(
            context.l10n.settings_appearance_maxDepthMarker_subtitleFull,
          ),
          secondary: const Icon(Icons.vertical_align_bottom),
          value: settings.showMaxDepthMarker,
          onChanged: (value) {
            ref.read(settingsProvider.notifier).setShowMaxDepthMarker(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_pinProfileOnScroll),
          subtitle: Text(
            context.l10n.settings_appearance_pinProfileOnScroll_subtitle,
          ),
          secondary: const Icon(Icons.vertical_align_top),
          value: settings.pinProfileOnScroll,
          onChanged: (value) {
            ref.read(settingsProvider.notifier).setPinProfileOnScroll(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(
            context.l10n.settings_appearance_pressureThresholdMarkers,
          ),
          subtitle: Text(
            context
                .l10n
                .settings_appearance_pressureThresholdMarkers_subtitleFull,
          ),
          secondary: const Icon(MdiIcons.divingScubaTank),
          value: settings.showPressureThresholdMarkers,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setShowPressureThresholdMarkers(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_gasSwitchMarkers),
          subtitle: Text(
            context.l10n.settings_appearance_gasSwitchMarkers_subtitle,
          ),
          secondary: const Icon(Icons.swap_horiz),
          value: settings.defaultShowGasSwitchMarkers,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setDefaultShowGasSwitchMarkers(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_lateGasSwitches),
          subtitle: Text(
            context.l10n.settings_appearance_lateGasSwitches_subtitle,
          ),
          secondary: const Icon(Icons.timer_off_outlined),
          value: settings.defaultShowLateGasSwitches,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setDefaultShowLateGasSwitches(value);
          },
        ),
      ),
      ViewOnlyLock(
        child: SwitchListTile(
          title: Text(context.l10n.settings_appearance_gasTimeline),
          subtitle: Text(context.l10n.settings_appearance_gasTimeline_subtitle),
          secondary: const Icon(Icons.timeline),
          value: settings.defaultShowGasTimeline,
          onChanged: (value) {
            ref
                .read(settingsProvider.notifier)
                .setDefaultShowGasTimeline(value);
          },
        ),
      ),
      ListTile(
        leading: const Icon(Icons.visibility),
        title: Text(
          context.l10n.settings_appearance_subsection_defaultVisibleMetrics,
        ),
        subtitle: Text(
          context.l10n.settings_appearance_metricsEnabledCount(
            _countEnabledMetrics(settings),
            _visibleMetricToggles(settings).length,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/settings/default-metrics'),
      ),
      ListTile(
        leading: const Icon(Icons.palette_outlined),
        title: Text(context.l10n.settings_appearance_metricColors),
        subtitle: Text(
          settings.profileMetricColors.isEmpty
              ? context.l10n.settings_appearance_metricColors_subtitleDefault
              : context.l10n
                    .settings_appearance_metricColors_subtitleCustomized(
                      settings.profileMetricColors.count,
                    ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/settings/metric-colors'),
      ),
      if (ViewerFullscreenModeTile.isSupported)
        const ViewOnlyLock(child: ViewerFullscreenModeTile()),
    ];
  }

  // ---------------------------------------------------------------------------
  // Site Details section
  // ---------------------------------------------------------------------------

  List<Widget> _buildSiteDetailsSettings(BuildContext context) {
    return [
      _buildDetailSectionsTile(context, '/settings/site-detail-sections'),
    ];
  }

  /// The "Section order and visibility" row, opening [location].
  Widget _buildDetailSectionsTile(BuildContext context, String location) {
    return ListTile(
      leading: const Icon(Icons.reorder),
      title: Text(
        context.l10n.settings_appearance_diveDetails_sectionOrderVisibility,
      ),
      subtitle: Text(
        context
            .l10n
            .settings_appearance_diveDetails_sectionOrderVisibility_subtitle,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(location),
    );
  }

  // ---------------------------------------------------------------------------
  // View mode helpers
  // ---------------------------------------------------------------------------

  ListViewMode _getCurrentViewMode(WidgetRef ref, String key) {
    return switch (key) {
      'dives' => ref.watch(settingsProvider.select((s) => s.diveListViewMode)),
      'sites' => ref.watch(settingsProvider.select((s) => s.siteListViewMode)),
      'trips' => ref.watch(settingsProvider.select((s) => s.tripListViewMode)),
      'equipment' => ref.watch(
        settingsProvider.select((s) => s.equipmentListViewMode),
      ),
      'buddies' => ref.watch(
        settingsProvider.select((s) => s.buddyListViewMode),
      ),
      'diveCenters' => ref.watch(
        settingsProvider.select((s) => s.diveCenterListViewMode),
      ),
      'certifications' => ref.watch(
        settingsProvider.select((s) => s.certificationListViewMode),
      ),
      'courses' => ref.watch(
        settingsProvider.select((s) => s.courseListViewMode),
      ),
      _ => ListViewMode.detailed,
    };
  }

  void _setViewMode(WidgetRef ref, String key, ListViewMode mode) {
    switch (key) {
      case 'dives':
        ref.read(settingsProvider.notifier).setDiveListViewMode(mode);
      case 'sites':
        ref.read(settingsProvider.notifier).setSiteListViewMode(mode);
      case 'trips':
        ref.read(settingsProvider.notifier).setTripListViewMode(mode);
      case 'equipment':
        ref.read(settingsProvider.notifier).setEquipmentListViewMode(mode);
      case 'buddies':
        ref.read(settingsProvider.notifier).setBuddyListViewMode(mode);
      case 'diveCenters':
        ref.read(settingsProvider.notifier).setDiveCenterListViewMode(mode);
      case 'certifications':
        ref.read(settingsProvider.notifier).setCertificationListViewMode(mode);
      case 'courses':
        ref.read(settingsProvider.notifier).setCourseListViewMode(mode);
    }
  }

  // ---------------------------------------------------------------------------
  // Display name helpers
  // ---------------------------------------------------------------------------

  String _getViewModeDisplayName(BuildContext context, ListViewMode mode) {
    final l10n = context.l10n;
    return switch (mode) {
      ListViewMode.detailed => l10n.enum_listViewMode_detailed,
      ListViewMode.compact => l10n.enum_listViewMode_compact,
      ListViewMode.dense => l10n.enum_listViewMode_dense,
      ListViewMode.table => l10n.enum_listViewMode_table,
    };
  }

  String _getMetricDisplayName(
    BuildContext context,
    ProfileRightAxisMetric metric,
  ) {
    final l10n = context.l10n;
    return switch (metric) {
      ProfileRightAxisMetric.temperature => l10n.enum_profileMetric_temperature,
      ProfileRightAxisMetric.pressure => l10n.enum_profileMetric_pressure,
      ProfileRightAxisMetric.heartRate => l10n.enum_profileMetric_heartRate,
      ProfileRightAxisMetric.sac => l10n.enum_profileMetric_sacRate,
      ProfileRightAxisMetric.ascentRate => l10n.enum_profileMetric_ascentRate,
      ProfileRightAxisMetric.ndl => l10n.enum_profileMetric_ndl,
      ProfileRightAxisMetric.ppO2 => l10n.enum_profileMetric_ppO2,
      ProfileRightAxisMetric.ppN2 => l10n.enum_profileMetric_ppN2,
      ProfileRightAxisMetric.ppHe => l10n.enum_profileMetric_ppHe,
      ProfileRightAxisMetric.gasDensity => l10n.enum_profileMetric_gasDensity,
      ProfileRightAxisMetric.gf => l10n.enum_profileMetric_gf,
      ProfileRightAxisMetric.surfaceGf => l10n.enum_profileMetric_surfaceGf,
      ProfileRightAxisMetric.meanDepth => l10n.enum_profileMetric_meanDepth,
      ProfileRightAxisMetric.tts => l10n.enum_profileMetric_tts,
      ProfileRightAxisMetric.gtr => l10n.enum_profileMetric_gtr,
      ProfileRightAxisMetric.cns => l10n.enum_profileMetric_cns,
      ProfileRightAxisMetric.otu => l10n.enum_profileMetric_otu,
      ProfileRightAxisMetric.o2CellMv => l10n.enum_profileMetric_o2CellMv,
      ProfileRightAxisMetric.buoyancy => l10n.enum_profileMetric_buoyancy,
      ProfileRightAxisMetric.aveloBuoyancy =>
        l10n.enum_profileMetric_aveloBuoyancy,
      ProfileRightAxisMetric.aveloGasRemaining =>
        l10n.enum_profileMetric_aveloGasRemaining,
      ProfileRightAxisMetric.computerRmv => l10n.enum_profileMetric_computerRmv,
      ProfileRightAxisMetric.trim => l10n.enum_profileMetric_trim,
    };
  }

  String _getAttributeDisplayName(
    BuildContext context,
    CardColorAttribute attr,
  ) {
    return switch (attr) {
      CardColorAttribute.none =>
        context.l10n.settings_appearance_cardColorAttribute_none,
      CardColorAttribute.depth =>
        context.l10n.settings_appearance_cardColorAttribute_depth,
      CardColorAttribute.duration =>
        context.l10n.settings_appearance_cardColorAttribute_duration,
      CardColorAttribute.temperature =>
        context.l10n.settings_appearance_cardColorAttribute_temperature,
    };
  }

  /// One entry per SwitchListTile on [DefaultVisibleMetricsPage], in the same
  /// order, so the enabled/total counts shown in the summary subtitle can
  /// never drift out of sync with what that page actually renders.
  List<bool> _visibleMetricToggles(AppSettings settings) => [
    settings.defaultShowTemperature,
    settings.defaultShowPressure,
    settings.defaultShowHeartRate,
    settings.defaultShowSac,
    settings.defaultShowEvents,
    settings.defaultShowPhotoMarkers,
    settings.showCeilingOnProfile,
    settings.defaultShowDecoZone,
    settings.showDecoStopsOnProfile,
    settings.showAscentRateColors,
    settings.defaultShowAscentRateLine,
    settings.showNdlOnProfile,
    settings.defaultShowTts,
    settings.defaultShowCns,
    settings.defaultShowOtu,
    settings.defaultShowPpO2,
    settings.defaultShowPpN2,
    settings.defaultShowPpHe,
    settings.defaultShowGasDensity,
    settings.defaultShowO2CellMv,
    settings.defaultShowCounterdiffusion,
    settings.defaultShowBuoyancy,
    settings.defaultShowAveloBuoyancy,
    settings.defaultShowAveloGasRemaining,
    settings.defaultShowComputerRmv,
    settings.defaultShowTrim,
    settings.defaultShowGf,
    settings.defaultShowSurfaceGf,
    settings.defaultShowMeanDepth,
  ];

  int _countEnabledMetrics(AppSettings settings) =>
      _visibleMetricToggles(settings).where((v) => v).length;
}
