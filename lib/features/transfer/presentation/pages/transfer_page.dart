import 'dart:async';

import 'package:flutter/material.dart';
import 'package:submersion/shared/widgets/export_destination_sheet.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/export/models/uddf_export_options.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/features/documents/presentation/helpers/document_export_flow.dart';
import 'package:submersion/features/settings/presentation/providers/csv_unit_mode_provider.dart';
import 'package:submersion/features/settings/presentation/providers/export_providers.dart';
import 'package:submersion/features/transfer/presentation/widgets/cloud_section_content.dart';
import 'package:submersion/features/transfer/presentation/widgets/computers_section_content.dart';
import 'package:submersion/features/transfer/presentation/widgets/nav_consoles_section_content.dart';
import 'package:submersion/features/transfer/presentation/widgets/csv_export_dialog.dart';
import 'package:submersion/features/transfer/presentation/widgets/inventory_report_sheet.dart';
import 'package:submersion/features/transfer/presentation/widgets/pdf_export_dialog.dart';
import 'package:submersion/features/transfer/presentation/widgets/service_report_sheet.dart';
import 'package:submersion/features/transfer/presentation/widgets/transfer_list_content.dart';
import 'package:submersion/features/universal_import/presentation/widgets/import_formats_text.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';

/// Main transfer page with master-detail layout on desktop.
///
/// On desktop (>=800px): Shows a split view with section list on left,
/// selected section content on right.
/// On narrower screens (<800px): Shows section list with navigation.
class TransferPage extends ConsumerWidget {
  const TransferPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      return MasterDetailScaffold(
        sectionId: 'transfer',
        masterBuilder: (context, onItemSelected, selectedId) =>
            TransferListContent(
              onItemSelected: onItemSelected,
              selectedId: selectedId,
              showAppBar: false,
            ),
        detailBuilder: (context, sectionId) =>
            _buildSectionContent(context, ref, sectionId),
        summaryBuilder: (context) => const _TransferSummaryWidget(),
      );
    }

    // Mobile: Check for selected section via query param
    String? selectedSection;
    try {
      selectedSection = GoRouterState.of(
        context,
      ).uri.queryParameters['selected'];
    } catch (_) {
      // GoRouter not available (e.g., in tests)
    }

    if (selectedSection != null) {
      // Show section detail page
      return _TransferSectionDetailPage(sectionId: selectedSection, ref: ref);
    }

    // Mobile: Show section list
    return const TransferMobileContent();
  }

  /// Builds the appropriate section content based on section ID.
  Widget _buildSectionContent(
    BuildContext context,
    WidgetRef ref,
    String sectionId,
  ) {
    switch (sectionId) {
      case 'import':
        return _ImportSectionContent(ref: ref);
      case 'export':
        return _ExportSectionContent(ref: ref);
      case 'computers':
        return const ComputersSectionContent();
      case 'navConsoles':
        return const NavConsolesSectionContent();
      case 'cloud':
        return const CloudSectionContent();
      default:
        return Center(
          child: Text(context.l10n.transfer_unknownSection(sectionId)),
        );
    }
  }
}

/// Mobile content showing section list for navigation.
class TransferMobileContent extends ConsumerWidget {
  const TransferMobileContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transferSections = ref.watch(transferSectionsProvider);
    return Scaffold(
      appBar: AppBar(
        title: FeatureAppBarTitle(
          featureId: 'transfer',
          title: context.l10n.transfer_appBar_title,
        ),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: transferSections.length,
        separatorBuilder: (context, index) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final section = transferSections[index];
          return _MobileTransferTile(section: section);
        },
      ),
    );
  }
}

/// Mobile detail page for transfer sections accessed via query params.
class _TransferSectionDetailPage extends ConsumerWidget {
  final String sectionId;
  final WidgetRef ref;

  const _TransferSectionDetailPage({
    required this.sectionId,
    required this.ref,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Find the section title
    final section = ref
        .watch(transferSectionsProvider)
        .where((s) => s.id == sectionId)
        .firstOrNull;
    final title =
        section?.titleBuilder(context) ?? context.l10n.transfer_appBar_title;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.l10n.transfer_detail_backTooltip,
          onPressed: () => context.go('/transfer'),
        ),
      ),
      body: _buildContent(context, ref),
    );
  }

  Widget _buildContent(BuildContext context, WidgetRef ref) {
    switch (sectionId) {
      case 'import':
        return _ImportSectionContent(ref: ref);
      case 'export':
        return _ExportSectionContent(ref: ref);
      case 'computers':
        return const ComputersSectionContent();
      case 'navConsoles':
        return const NavConsolesSectionContent();
      case 'cloud':
        return const CloudSectionContent();
      default:
        return Center(
          child: Text(context.l10n.transfer_unknownSection(sectionId)),
        );
    }
  }
}

class _MobileTransferTile extends StatelessWidget {
  final TransferSection section;

  const _MobileTransferTile({required this.section});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = section.color ?? colorScheme.primary;

    return ListTile(
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(section.icon, color: color, size: 24),
      ),
      title: Text(
        section.titleBuilder(context),
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        section.subtitleBuilder(context),
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      trailing: Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
      onTap: () => _navigateToSection(context, section.id),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }

  void _navigateToSection(BuildContext context, String sectionId) {
    final state = GoRouterState.of(context);
    final currentPath = state.uri.path;
    context.go('$currentPath?selected=$sectionId');
  }
}

// ============================================================================
// SECTION CONTENT WIDGETS
// ============================================================================

/// Import section content
class _ImportSectionContent extends ConsumerWidget {
  final WidgetRef ref;

  const _ImportSectionContent({required this.ref});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final formats = ImportFormatsText(
      context.l10n,
      readsDatabases: ref.watch(deviceCapabilitiesProvider).sqliteImport,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          transferSectionHeader(
            context,
            context.l10n.transfer_import_sectionHeader,
          ),
          const SizedBox(height: 8),
          // Universal Import (primary entry point)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              button: true,
              label: context.l10n.transfer_import_fileImportSemanticLabel,
              child: InkWell(
                onTap: () => context.push('/transfer/import-wizard'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.upload_file,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.l10n.transfer_import_fileImportTitle,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formats.transferSubtitle,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildInfoCard(
            context,
            context.l10n.transfer_import_aboutTitle,
            formats.transferAbout,
          ),
        ],
      ),
    );
  }
}

/// Export section content
class _ExportSectionContent extends ConsumerWidget {
  final WidgetRef ref;

  const _ExportSectionContent({required this.ref});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          transferSectionHeader(
            context,
            context.l10n.transfer_export_sectionHeader,
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf),
                  title: Text(context.l10n.transfer_export_pdfTitle),
                  subtitle: Text(context.l10n.transfer_export_pdfSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _handlePdfExport(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.code),
                  title: Text(context.l10n.transfer_export_uddfTitle),
                  subtitle: Text(context.l10n.transfer_export_uddfSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(
                    _showExportOptions(
                      context,
                      ref,
                      title: context.l10n.transfer_export_uddfTitle,
                      offerRawData: true,
                      shareAction: (options) => ref
                          .read(exportNotifierProvider.notifier)
                          .exportDivesToUddf(options),
                      saveAction: (options) => ref
                          .read(exportNotifierProvider.notifier)
                          .saveUddfToFile(options),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.table_chart),
                  title: Text(context.l10n.transfer_export_csvTitle),
                  subtitle: Text(context.l10n.transfer_export_csvSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _handleCsvExport(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.folder_zip_outlined),
                  title: Text(context.l10n.transfer_export_documentsTitle),
                  subtitle: Text(
                    context.l10n.transfer_export_documentsSubtitle,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(exportAllDocuments(context, ref)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          transferSectionHeader(
            context,
            context.l10n.transfer_export_multiFormatHeader,
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.grid_on),
                  title: Text(context.l10n.transfer_export_excelTitle),
                  subtitle: Text(context.l10n.transfer_export_excelSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(
                    _showExportOptions(
                      context,
                      ref,
                      title: context.l10n.transfer_export_excelTitle,
                      shareAction: (_) => ref
                          .read(exportNotifierProvider.notifier)
                          .exportToExcel(),
                      saveAction: (_) => ref
                          .read(exportNotifierProvider.notifier)
                          .saveExcelToFile(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(context.l10n.transfer_export_inventoryTitle),
                  subtitle: Text(
                    context.l10n.transfer_export_inventorySubtitle,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(_exportInventory(context, ref)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.fact_check_outlined),
                  title: Text(context.l10n.transfer_export_serviceReportTitle),
                  subtitle: Text(
                    context.l10n.transfer_export_serviceReportSubtitle,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(_exportServiceReport(context, ref)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.build_circle_outlined),
                  title: Text(context.l10n.transfer_export_maintenanceTitle),
                  subtitle: Text(
                    context.l10n.transfer_export_maintenanceSubtitle,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(
                    _showExportOptions(
                      context,
                      ref,
                      title: context.l10n.transfer_export_maintenanceTitle,
                      shareAction: (_) => ref
                          .read(exportNotifierProvider.notifier)
                          .exportMaintenanceLog(),
                      saveAction: (_) => ref
                          .read(exportNotifierProvider.notifier)
                          .saveMaintenanceLogToFile(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.map),
                  title: Text(context.l10n.transfer_export_kmlTitle),
                  subtitle: Text(context.l10n.transfer_export_kmlSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(
                    _showExportOptions(
                      context,
                      ref,
                      title: context.l10n.transfer_export_kmlTitle,
                      shareAction: (_) => ref
                          .read(exportNotifierProvider.notifier)
                          .exportToKml(),
                      saveAction: (_) => ref
                          .read(exportNotifierProvider.notifier)
                          .saveKmlToFile(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildInfoCard(
            context,
            context.l10n.transfer_export_aboutTitle,
            context.l10n.transfer_export_aboutContent,
            action: TextButton(
              onPressed: () => context.push('/settings/backup'),
              child: Text(context.l10n.transfer_export_backupLink),
            ),
          ),
        ],
      ),
    );
  }

  /// Handle PDF export with options dialog, then share/save options.
  Future<void> _handlePdfExport(BuildContext context, WidgetRef ref) async {
    // Show the PDF export options dialog first
    final options = await PdfExportDialog.show(context);

    // User cancelled or context no longer valid
    if (options == null || !context.mounted) return;

    // Now show share/save options
    await _showExportOptions(
      context,
      ref,
      title: context.l10n.transfer_export_pdfTitle,
      shareAction: (_) =>
          ref.read(exportNotifierProvider.notifier).exportDivesToPdf(options),
      saveAction: (_) =>
          ref.read(exportNotifierProvider.notifier).savePdfToFile(options),
    );
  }

  /// Handle CSV export with type and units dialog, then share/save options.
  Future<void> _handleCsvExport(BuildContext context, WidgetRef ref) async {
    final request = await CsvExportDialog.show(
      context,
      initialUnitMode: ref.read(csvUnitModeProvider),
    );
    if (request == null || !context.mounted) return;
    if (request.type.hasUnits) {
      unawaited(ref.read(csvUnitModeProvider.notifier).set(request.unitMode));
    }
    final mode = request.unitMode;

    final notifier = ref.read(exportNotifierProvider.notifier);
    switch (request.type) {
      case CsvExportType.dives:
        await _showExportOptions(
          context,
          ref,
          title: context.l10n.transfer_csvExport_optionDivesTitle,
          shareAction: (_) => notifier.exportDivesToCsv(unitMode: mode),
          saveAction: (_) => notifier.saveDivesCsvToFile(unitMode: mode),
        );
      case CsvExportType.sites:
        await _showExportOptions(
          context,
          ref,
          title: context.l10n.transfer_csvExport_optionSitesTitle,
          shareAction: (_) => notifier.exportSitesToCsv(unitMode: mode),
          saveAction: (_) => notifier.saveSitesCsvToFile(unitMode: mode),
        );
      case CsvExportType.equipment:
        await _showExportOptions(
          context,
          ref,
          title: context.l10n.transfer_csvExport_optionEquipmentTitle,
          shareAction: (_) => notifier.exportEquipmentToCsv(unitMode: mode),
          saveAction: (_) => notifier.saveEquipmentCsvToFile(unitMode: mode),
        );
      case CsvExportType.fills:
        await _showExportOptions(
          context,
          ref,
          title: context.l10n.transfer_csvExport_optionFillsTitle,
          shareAction: (_) => notifier.exportFillsToCsv(unitMode: mode),
          saveAction: (_) => notifier.saveFillsCsvToFile(unitMode: mode),
        );
      case CsvExportType.observations:
        await _showExportOptions(
          context,
          ref,
          title: context.l10n.transfer_csvExport_optionObservationsTitle,
          shareAction: (_) => notifier.exportObservationsToCsv(),
          saveAction: (_) => notifier.saveObservationsCsvToFile(),
        );
    }
  }

  Future<void> _handleExport(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() exportFn,
  ) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogContext) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 24),
            Text(context.l10n.transfer_export_progressExporting),
          ],
        ),
      ),
    );

    try {
      await exportFn();
      if (context.mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            Navigator.of(context, rootNavigator: true).pop();
            final state = ref.read(exportNotifierProvider);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  state.message ?? context.l10n.transfer_export_completed,
                ),
                backgroundColor: state.status == ExportStatus.success
                    ? Colors.green
                    : Colors.red,
              ),
            );
            ref.read(exportNotifierProvider.notifier).reset();
          }
        });
      }
    } catch (e) {
      if (context.mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            Navigator.of(context, rootNavigator: true).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(context.l10n.transfer_export_failed('$e')),
                backgroundColor: Colors.red,
              ),
            );
          }
        });
      }
    }
  }

  /// The inventory's options, then the usual Share or Save choice.
  Future<void> _exportInventory(BuildContext context, WidgetRef ref) async {
    final options = await InventoryReportSheet.show(context);
    if (options == null || !context.mounted) return;
    final notifier = ref.read(exportNotifierProvider.notifier);
    await _showExportOptions(
      context,
      ref,
      title: context.l10n.transfer_export_inventoryTitle,
      shareAction: (_) =>
          notifier.exportEquipmentInventory(options, save: false),
      saveAction: (_) => notifier.exportEquipmentInventory(options, save: true),
    );
  }

  /// The service report's options, then the usual Share or Save choice.
  Future<void> _exportServiceReport(BuildContext context, WidgetRef ref) async {
    final options = await ServiceReportSheet.show(context);
    if (options == null || !context.mounted) return;
    final notifier = ref.read(exportNotifierProvider.notifier);
    await _showExportOptions(
      context,
      ref,
      title: context.l10n.transfer_export_serviceReportTitle,
      shareAction: (_) => notifier.exportServiceReport(options, save: false),
      saveAction: (_) => notifier.exportServiceReport(options, save: true),
    );
  }

  /// Show export options dialog (Share vs Save to File).
  Future<void> _showExportOptions(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required Future<void> Function(UddfExportOptions options) shareAction,
    required Future<void> Function(UddfExportOptions options) saveAction,
    bool offerRawData = false,
  }) async {
    // The shared sheet, not a second copy of it. This page used to inline its
    // own share/save sheet built from the same four l10n keys; keeping both
    // meant the raw data toggle would have to be added and maintained twice.
    final choice = await showExportDestinationSheetWithOptions(
      context,
      title: title,
      showRawDataToggle: offerRawData,
    );
    if (choice == null || !context.mounted) return;

    final options = choice.options;
    final action = switch (choice.destination) {
      ExportDestination.share => shareAction,
      ExportDestination.saveToFile => saveAction,
    };
    _handleExport(context, ref, () => action(options));
  }
}

/// Summary widget shown when no section is selected (desktop)
class _TransferSummaryWidget extends StatelessWidget {
  const _TransferSummaryWidget();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.sync_alt,
              size: 64,
              color: colorScheme.primary.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.transfer_summary_title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.transfer_summary_description,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            context.l10n.transfer_summary_selectSection,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// HELPER WIDGETS
// ============================================================================

Widget _buildInfoCard(
  BuildContext context,
  String title,
  String content, {
  Widget? action,
}) {
  return Card(
    color: Theme.of(
      context,
    ).colorScheme.primaryContainer.withValues(alpha: 0.3),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(content, style: Theme.of(context).textTheme.bodySmall),
          if (action != null) ...[const SizedBox(height: 8), action],
        ],
      ),
    ),
  );
}
