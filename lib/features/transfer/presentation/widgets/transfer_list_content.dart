import 'package:flutter/material.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/universal_import/presentation/widgets/import_formats_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

/// Transfer section data model.
class TransferSection {
  final String id;
  final IconData icon;
  final String Function(BuildContext) titleBuilder;
  final String Function(BuildContext) subtitleBuilder;
  final Color? color;

  const TransferSection({
    required this.id,
    required this.icon,
    required this.titleBuilder,
    required this.subtitleBuilder,
    this.color,
  });
}

/// List of all transfer sections.
final transferSections = [
  TransferSection(
    id: 'import',
    icon: Icons.file_download,
    titleBuilder: (context) => context.l10n.transfer_section_importTitle,
    subtitleBuilder: (context) => context.l10n.transfer_section_importSubtitle,
    color: Colors.green,
  ),
  TransferSection(
    id: 'export',
    icon: Icons.file_upload,
    titleBuilder: (context) => context.l10n.transfer_section_exportTitle,
    subtitleBuilder: (context) => context.l10n.transfer_section_exportSubtitle,
    color: Colors.blue,
  ),
  TransferSection(
    id: 'computers',
    icon: Icons.bluetooth,
    titleBuilder: (context) => context.l10n.transfer_section_computersTitle,
    subtitleBuilder: (context) =>
        context.l10n.transfer_section_computersSubtitle,
    color: Colors.indigo,
  ),
  TransferSection(
    id: 'navConsoles',
    icon: Icons.route,
    titleBuilder: (context) => context.l10n.transfer_section_navConsolesTitle,
    subtitleBuilder: (context) =>
        context.l10n.transfer_section_navConsolesSubtitle,
    color: Colors.indigo,
  ),
  TransferSection(
    id: 'cloud',
    icon: Icons.cloud_download,
    titleBuilder: (context) => context.l10n.transfer_section_cloudTitle,
    subtitleBuilder: (context) => context.l10n.transfer_section_cloudSubtitle,
    color: Colors.teal,
  ),
];

/// The small heading over a group of cards in a Transfer section.
Widget transferSectionHeader(BuildContext context, String title) {
  return Text(
    title,
    style: Theme.of(context).textTheme.titleSmall?.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.bold,
    ),
  );
}

/// The sections that need a device's own Bluetooth or USB.
const _deviceSections = {'computers', 'navConsoles'};

/// The sections this device offers: every one natively, and no dive
/// computers or navigation consoles in a browser, which has no Bluetooth or
/// USB to reach them. A device that cannot open SQLite files names no other
/// apps' logbooks under Import (issue #5945).
final transferSectionsProvider = Provider<List<TransferSection>>((ref) {
  final caps = ref.watch(deviceCapabilitiesProvider);
  return [
    for (final section in transferSections)
      if (caps.diveComputerDownload || !_deviceSections.contains(section.id))
        section.id == 'import' && !caps.sqliteImport
            ? _importSectionWithoutDatabases(section)
            : section,
  ];
});

/// [section] with a subtitle that names only files.
TransferSection _importSectionWithoutDatabases(TransferSection section) =>
    TransferSection(
      id: section.id,
      icon: section.icon,
      titleBuilder: section.titleBuilder,
      subtitleBuilder: (context) => ImportFormatsText(
        context.l10n,
        readsDatabases: false,
      ).transferSectionSubtitle,
      color: section.color,
    );

/// Content widget for the transfer section list, used in master-detail layout.
class TransferListContent extends ConsumerWidget {
  final void Function(String?)? onItemSelected;
  final String? selectedId;
  final bool showAppBar;

  const TransferListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transferSections = ref.watch(transferSectionsProvider);
    final listContent = KeyboardListNavigator(
      keys: [for (final s in transferSections) s.id],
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
        itemCount: transferSections.length,
        separatorBuilder: (context, index) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final section = transferSections[index];
          final isSelected = selectedId == section.id;

          return KeyboardListItem(
            navigationKey: section.id,
            child: _TransferSectionTile(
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
      appBar: AppBar(title: Text(context.l10n.transfer_appBar_title)),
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
            context.l10n.transfer_appBar_title,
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

class _TransferSectionTile extends StatelessWidget {
  final TransferSection section;
  final bool isSelected;
  final VoidCallback onTap;

  const _TransferSectionTile({
    required this.section,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = section.color ?? colorScheme.primary;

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
          section.titleBuilder(context),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
        subtitle: Text(
          section.subtitleBuilder(context),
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
}
