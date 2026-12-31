import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/detail_section_order.dart'
    as section_order;
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Identifies each configurable card on the Site Details page.
///
/// Declaration order is the default display order (issue #3387), planning
/// first: what the site is and whether it suits the diver, then how to get
/// in and when, then what is down there, then the diver's own history and
/// records. The map card and the name header above these cards are pinned,
/// so neither appears here; everything below them is the diver's to
/// arrange.
///
/// An order a diver has saved is kept as saved. This order also decides
/// where a card missing from a saved order joins it: right after its
/// nearest preceding card here (see `section_order.ensureAllSections`).
///
/// The two pairs in `kSiteDetailSectionPairs` are declared adjacently, in
/// left-then-right order, so the default order already reads the way the
/// paired layout renders.
enum SiteDetailSectionId {
  description,

  /// Media from the dives logged at the site (issues #4502, #5365), right
  /// after the description so a diver sees the site before planning it.
  divePhotos,
  depth,
  difficulty,
  rating,
  hazards,
  access,
  location,

  /// Address, phone, email and website (issue #5073), after the location
  /// they belong to.
  contact,

  /// Opening days and hours by season, with whether it is open now.
  openingHours,

  /// The weather now and for the next five days (issue #6022).
  weather,
  tide,

  /// The site's underwater terrain in 3D, inline.
  seascape,
  features,
  marineLife,
  reefHealth,

  /// The diver's other sites and the built-in sites close by (issue
  /// #5159), as a built-in site's page lists them, so a site added from
  /// the catalogue keeps the list it had there.
  nearby,
  media,
  diveStatistics,
  notes,
  tags,
  altitude,

  /// Documents filed under the site (issue #2613).
  documents;

  /// Icon standing in for the card in the display-options menu and, in the
  /// list layout, on the card's folded header row.
  IconData get icon {
    return switch (this) {
      diveStatistics => Icons.scuba_diving,
      description => Icons.description_outlined,
      divePhotos => Icons.collections_outlined,
      location => Icons.public,
      seascape => Icons.view_in_ar,
      depth => Icons.vertical_align_bottom,
      altitude => Icons.terrain,
      features => Icons.place_outlined,
      weather => Icons.wb_sunny_outlined,
      tide => Icons.waves,
      reefHealth => Icons.water_outlined,
      nearby => Icons.near_me_outlined,
      marineLife => Icons.pets,
      media => Icons.photo_library_outlined,
      tags => Icons.label_outline,
      difficulty => Icons.pool,
      rating => Icons.star_outline,
      hazards => Icons.warning_amber,
      access => Icons.directions,
      contact => Icons.contact_phone_outlined,
      openingHours => Icons.schedule,
      notes => Icons.notes,
      documents => Icons.folder_copy_outlined,
    };
  }

  /// The title the card itself shows, so the menu and the page agree.
  String localizedDisplayName(AppLocalizations l10n) {
    return switch (this) {
      diveStatistics => l10n.diveSites_detail_section_divesAtSite,
      description => l10n.diveSites_detail_section_description,
      divePhotos => l10n.media_siteDivePhotos_title,
      location => l10n.diveSites_detail_section_location,
      seascape => l10n.dive3d_seascape_siteTitle,
      depth => l10n.diveSites_detail_section_depthRange,
      altitude => l10n.diveSites_detail_section_altitude,
      features => l10n.siteFeature_sectionTitle,
      weather => l10n.siteWeather_title,
      tide => l10n.tides_title,
      reefHealth => l10n.reef_section_title,
      nearby => l10n.diveSites_picker_nearby,
      marineLife => l10n.marineLife_siteSection_title,
      media => l10n.media_siteMediaSection_title,
      tags => l10n.diveLog_detail_section_tags,
      difficulty => l10n.diveSites_detail_section_difficultyLevel,
      rating => l10n.diveSites_detail_section_rating,
      hazards => l10n.diveSites_detail_section_hazards,
      access => l10n.diveSites_detail_section_access,
      contact => l10n.diveSites_detail_section_contact,
      openingHours => l10n.diveSites_detail_section_openingHours,
      notes => l10n.diveSites_detail_section_notes,
      documents => l10n.documents_section_title,
    };
  }

  /// One-line description shown below the name on the settings page.
  String localizedDescription(AppLocalizations l10n) {
    return switch (this) {
      diveStatistics => l10n.siteDetailSection_diveStatistics_description,
      description => l10n.siteDetailSection_description_description,
      divePhotos => l10n.siteDetailSection_divePhotos_description,
      location => l10n.siteDetailSection_location_description,
      seascape => l10n.siteDetailSection_seascape_description,
      depth => l10n.siteDetailSection_depth_description,
      altitude => l10n.siteDetailSection_altitude_description,
      features => l10n.siteDetailSection_features_description,
      weather => l10n.siteDetailSection_weather_description,
      tide => l10n.siteDetailSection_tide_description,
      reefHealth => l10n.siteDetailSection_reefHealth_description,
      nearby => l10n.siteDetailSection_nearby_description,
      marineLife => l10n.siteDetailSection_marineLife_description,
      media => l10n.siteDetailSection_media_description,
      tags => l10n.siteDetailSection_tags_description,
      difficulty => l10n.siteDetailSection_difficulty_description,
      rating => l10n.siteDetailSection_rating_description,
      hazards => l10n.siteDetailSection_hazards_description,
      access => l10n.siteDetailSection_access_description,
      contact => l10n.siteDetailSection_contact_description,
      openingHours => l10n.siteDetailSection_openingHours_description,
      notes => l10n.siteDetailSection_notes_description,
      documents => l10n.siteDetailSection_documents_description,
    };
  }
}

/// Visibility, order and fold state for one Site Details card.
///
/// Stored as a JSON list in `diver_settings.site_detail_sections`, in the
/// same shape as the Dive Details list.
class SiteDetailSectionConfig {
  final SiteDetailSectionId id;
  final bool visible;

  /// Whether the list layout shows this card unfolded. Ignored by the
  /// detailed layout. Kept here rather than in page state so a site reopens
  /// the way the diver left it.
  final bool expanded;

  const SiteDetailSectionConfig({
    required this.id,
    required this.visible,
    this.expanded = false,
  });

  SiteDetailSectionConfig copyWith({bool? visible, bool? expanded}) {
    return SiteDetailSectionConfig(
      id: id,
      visible: visible ?? this.visible,
      expanded: expanded ?? this.expanded,
    );
  }

  /// Folded is the default, so the flag is written only when set: a diver
  /// who never unfolds anything stores, and syncs, no fold state at all.
  Map<String, dynamic> toJson() => {
    'id': id.name,
    'visible': visible,
    if (expanded) 'expanded': true,
  };

  factory SiteDetailSectionConfig.fromJson(Map<String, dynamic> json) {
    final idStr = json['id'] as String;
    final id = SiteDetailSectionId.values.firstWhere((e) => e.name == idStr);
    return SiteDetailSectionConfig(
      id: id,
      visible: json['visible'] as bool? ?? true,
      expanded: json['expanded'] as bool? ?? false,
    );
  }

  static SiteDetailSectionConfig? tryFromJson(Map<String, dynamic> json) {
    try {
      return SiteDetailSectionConfig.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  static const List<SiteDetailSectionConfig> defaultSections = [
    SiteDetailSectionConfig(id: SiteDetailSectionId.description, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.divePhotos, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.depth, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.difficulty, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.rating, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.hazards, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.access, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.location, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.contact, visible: true),
    SiteDetailSectionConfig(
      id: SiteDetailSectionId.openingHours,
      visible: true,
    ),
    SiteDetailSectionConfig(id: SiteDetailSectionId.weather, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.tide, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.seascape, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.features, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.marineLife, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.reefHealth, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.nearby, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.media, visible: true),
    SiteDetailSectionConfig(
      id: SiteDetailSectionId.diveStatistics,
      visible: true,
    ),
    SiteDetailSectionConfig(id: SiteDetailSectionId.notes, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.tags, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.altitude, visible: true),
    SiteDetailSectionConfig(id: SiteDetailSectionId.documents, visible: true),
  ];

  /// [sections] reordered as if [rendered] had its [oldIndex] entry dropped
  /// at [newIndex]; cards outside [rendered] keep their place. See
  /// `section_order.moveRenderedSection`.
  static List<SiteDetailSectionConfig> moveRenderedSection(
    List<SiteDetailSectionConfig> sections,
    List<SiteDetailSectionId> rendered,
    int oldIndex,
    int newIndex,
  ) => section_order
      .moveRenderedSection<SiteDetailSectionConfig, SiteDetailSectionId>(
        sections,
        (s) => s.id,
        rendered,
        oldIndex,
        newIndex,
      );

  /// [sections] with every missing card added, visible, where the default
  /// order puts it. See `section_order.ensureAllSections`.
  static List<SiteDetailSectionConfig> ensureAllSections(
    List<SiteDetailSectionConfig> sections,
  ) => section_order
      .ensureAllSections<SiteDetailSectionConfig, SiteDetailSectionId>(
        sections,
        (s) => s.id,
        SiteDetailSectionId.values,
        (id) => SiteDetailSectionConfig(id: id, visible: true),
      );

  static String sectionsToJson(List<SiteDetailSectionConfig> sections) {
    return jsonEncode(sections.map((s) => s.toJson()).toList());
  }

  /// The saved list, or the defaults when [json] is null, empty or
  /// unreadable. Unknown ids are dropped; missing ones are added.
  static List<SiteDetailSectionConfig> sectionsFromJson(String? json) {
    if (json == null || json.isEmpty) return List.of(defaultSections);
    try {
      final decoded = jsonDecode(json) as List;
      final sections = decoded
          .whereType<Map<String, dynamic>>()
          .map(tryFromJson)
          .whereType<SiteDetailSectionConfig>()
          .toList();
      if (sections.isEmpty) return List.of(defaultSections);
      return ensureAllSections(sections);
    } catch (_) {
      return List.of(defaultSections);
    }
  }
}
