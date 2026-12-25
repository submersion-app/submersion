import 'package:flutter/material.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/haptic_feedback_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/set_up_device/settings_root_set_up_card.dart';
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

/// Settings section data model.
///
/// Row colors are not stored here: they resolve at build time from the
/// [FeatureAccentColors] palette under the `settings-<id>` key, so the
/// settings root and the rest of the app share one source of truth.
class SettingsSection {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;

  const SettingsSection({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}

/// Resolves a settings row's accent, falling back to the theme's primary
/// color when the palette has no entry for the section.
Color settingsSectionColor(BuildContext context, String sectionId) {
  final accents = Theme.of(context).extension<FeatureAccentColors>();
  return accents?.of('settings-$sectionId') ??
      Theme.of(context).colorScheme.primary;
}

/// List of all settings sections.
const settingsSections = [
  SettingsSection(
    id: 'about',
    icon: Icons.info_outline,
    title: 'About',
    subtitle: 'App info & licenses',
  ),
  SettingsSection(
    id: 'appearance',
    icon: Icons.palette,
    title: 'Appearance',
    subtitle: 'Theme & display',
  ),
  SettingsSection(
    id: 'data',
    icon: Icons.storage,
    title: 'Data',
    subtitle: 'Backups, sync and photos',
  ),
  SettingsSection(
    id: 'dataSources',
    icon: Icons.favorite,
    title: 'Apple HealthKit',
    subtitle: 'Health data integration',
  ),
  SettingsSection(
    id: 'profile',
    icon: Icons.person,
    title: 'Diver Profile',
    subtitle: 'Active diver & profiles',
  ),
  SettingsSection(
    id: 'safety',
    icon: Icons.health_and_safety_outlined,
    title: 'Safety',
    subtitle: 'Review rules, decompression & equipment',
  ),
  SettingsSection(
    id: 'security',
    icon: Icons.lock_outline,
    title: 'App Security',
    subtitle: 'App lock & database encryption',
  ),
  SettingsSection(
    id: 'manage',
    icon: Icons.folder_shared,
    title: 'Manage',
    subtitle: 'Dive types & cylinder presets',
  ),
  SettingsSection(
    id: 'network',
    icon: Icons.lan_outlined,
    title: 'Network',
    subtitle: 'Proxy server',
  ),
  SettingsSection(
    id: 'notifications',
    icon: Icons.notifications_outlined,
    title: 'Notifications',
    subtitle: 'Service reminders',
  ),
  SettingsSection(
    id: 'sharedData',
    icon: Icons.share,
    title: 'Shared data',
    subtitle: 'Share sites, trips and equipment across profiles',
  ),
  SettingsSection(
    id: 'units',
    icon: Icons.straighten,
    title: 'Units',
    subtitle: 'Measurement preferences',
  ),
];

/// The sections that hold nothing but parts of the logbook to change.
const _changingSections = {'manage', 'sharedData'};

/// The sections this device shows: data sources need the health import of
/// an iPhone, security needs a lock or encryption to offer, and shared data
/// needs a second diver. A view-only browser shows none that only change
/// the logbook.
List<SettingsSection> visibleSettingsSections({
  required DeviceCapabilities caps,
  required int diverCount,
}) => settingsSections
    .where(
      (s) => s.id != 'dataSources' || (HostPlatform.isIOS && caps.healthImport),
    )
    .where(
      (s) =>
          s.id != 'security' || caps.biometricLock || caps.databaseEncryption,
    )
    .where((s) => s.id != 'sharedData' || diverCount >= 2)
    .where((s) => offersLogbookChanges || !_changingSections.contains(s.id))
    .toList();

/// Content widget for the settings section list, used in master-detail layout.
class SettingsListContent extends ConsumerWidget {
  final void Function(String?)? onItemSelected;
  final String? selectedId;
  final bool showAppBar;

  const SettingsListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debugEnabled = ref.watch(debugModeNotifierProvider);
    final allDiversAsync = ref.watch(allDiversProvider);
    final diverCount = allDiversAsync.valueOrNull?.length ?? 0;

    final sections = visibleSettingsSections(
      caps: ref.watch(deviceCapabilitiesProvider),
      diverCount: diverCount,
    );

    // Insert Debug section just before About when debug mode is enabled
    if (debugEnabled) {
      final aboutIndex = sections.indexWhere((s) => s.id == 'about');
      final insertIndex = aboutIndex >= 0 ? aboutIndex : sections.length;
      sections.insert(
        insertIndex,
        const SettingsSection(
          id: 'debug',
          icon: Icons.bug_report_outlined,
          title: 'Debug',
          subtitle: 'Logs & diagnostics',
        ),
      );
    }

    // The setup card is row 0 of the list itself: it scrolls with the
    // sections and cannot overflow the viewport in either variant.
    final listContent = KeyboardListNavigator(
      keys: [for (final s in sections) s.id],
      currentKey: selectedId,
      onMove: (id) => moveListCursor(
        context,
        canOpen: onItemSelected != null,
        open: () => onItemSelected!(id),
        highlight: () {},
      ),
      onActivate: (id) => onItemSelected?.call(id),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: sections.length + 1,
        separatorBuilder: (context, index) =>
            index == 0 ? const SizedBox.shrink() : const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index == 0) {
            return SettingsRootSetUpCard.desktop(selectedSectionId: selectedId);
          }
          final section = sections[index - 1];
          final isSelected = selectedId == section.id;

          return KeyboardListItem(
            navigationKey: section.id,
            child: _SettingsSectionTile(
              section: section,
              isSelected: isSelected,
              onTap: () {
                if (onItemSelected != null) {
                  onItemSelected!(section.id);
                }
              },
            ),
          );
        },
      ),
    );

    if (!showAppBar) {
      return Column(
        children: [
          _buildCompactAppBar(context),
          Expanded(child: listContent),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.settings_appBar_title)),
      body: listContent,
    );
  }

  Widget _buildCompactAppBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8, height: 40),
          Text(
            context.l10n.settings_appBar_title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _SettingsSectionTile extends StatelessWidget {
  final SettingsSection section;
  final bool isSelected;
  final VoidCallback onTap;

  const _SettingsSectionTile({
    required this.section,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = settingsSectionColor(context, section.id);
    final localizedTitle = _getLocalizedTitle(context, section.id);
    final localizedSubtitle = _getLocalizedSubtitle(context, section.id);

    return Material(
      color: isSelected
          ? colorScheme.primaryContainer.withValues(alpha: 0.3)
          : Colors.transparent,
      child: ListTile(
        leading: ExcludeSemantics(
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(section.icon, color: color, size: 24),
          ),
        ),
        title: Text(
          localizedTitle,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
        subtitle: Text(
          localizedSubtitle,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        trailing: ExcludeSemantics(
          child: Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
        ),
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
    );
  }

  String _getLocalizedTitle(BuildContext context, String id) {
    switch (id) {
      case 'profile':
        return context.l10n.settings_section_diverProfile_title;
      case 'units':
        return context.l10n.settings_section_units_title;
      case 'appearance':
        return context.l10n.settings_section_appearance_title;
      case 'network':
        return context.l10n.settings_section_network_title;
      case 'notifications':
        return context.l10n.settings_section_notifications_title;
      case 'manage':
        return context.l10n.settings_section_manage_title;
      case 'data':
        return context.l10n.settings_section_data_title;
      case 'about':
        return context.l10n.settings_section_about_title;
      case 'dataSources':
        return context.l10n.settings_section_dataSources_title;
      case 'sharedData':
        return context.l10n.settings_sharedData_sectionTitle;
      case 'safety':
        return context.l10n.settings_section_safety_title;
      case 'security':
        return context.l10n.settings_section_security_title;
      case 'debug':
        return context.l10n.settings_section_debug_title;
      default:
        return section.title;
    }
  }

  String _getLocalizedSubtitle(BuildContext context, String id) {
    switch (id) {
      case 'profile':
        return context.l10n.settings_section_diverProfile_subtitle;
      case 'units':
        return context.l10n.settings_section_units_subtitle;
      case 'appearance':
        return context.l10n.settings_section_appearance_subtitle;
      case 'network':
        return context.l10n.settings_section_network_subtitle;
      case 'notifications':
        return notificationsSectionSubtitle(context);
      case 'manage':
        return context.l10n.settings_section_manage_subtitle;
      case 'data':
        return context.l10n.settings_section_data_tagline;
      case 'about':
        return context.l10n.settings_section_about_subtitle;
      case 'dataSources':
        return context.l10n.settings_section_dataSources_subtitle;
      case 'sharedData':
        return context.l10n.settings_sharedData_sectionSubtitle;
      case 'safety':
        return context.l10n.settings_section_safety_subtitle;
      case 'security':
        return context.l10n.settings_section_security_subtitle;
      case 'debug':
        return context.l10n.settings_section_debug_subtitle;
      default:
        return section.subtitle;
    }
  }
}
