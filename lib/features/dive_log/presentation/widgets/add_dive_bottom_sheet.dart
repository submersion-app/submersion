import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/dive_day_location.dart';
import 'package:submersion/features/dive_day/presentation/dive_day_availability.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Shows a bottom sheet with options for adding a dive:
/// - Log Dive Manually
/// - Import from Computer
///
/// [onLogManually] is called when "Log Dive Manually" is tapped.
/// "Import from Computer" navigates directly to the dive computers page.
void showAddDiveBottomSheet({
  required BuildContext context,
  required VoidCallback onLogManually,
  required VoidCallback onPlanDive,
}) {
  final caps = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(deviceCapabilitiesProvider);
  showModalBottomSheet(
    context: context,
    // As tall as its rows, up to the screen: at the default cap the sheet
    // scrolled its last row off a short phone once Dive day joined the list
    // (issue #6052).
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      // Scrolls so a short viewport (or a large text scale) never clips
      // the last entries; the sheet's own height cap stays in charge.
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  sheetContext.l10n.diveLog_listPage_fab_addDive,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.edit_note),
                title: Text(
                  sheetContext.l10n.diveLog_listPage_bottomSheet_logManually,
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  onLogManually();
                },
              ),
              ListTile(
                leading: const Icon(Icons.event_available_outlined),
                title: Text(
                  sheetContext.l10n.diveLog_listPage_bottomSheet_planDive,
                ),
                subtitle: Text(
                  sheetContext
                      .l10n
                      .diveLog_listPage_bottomSheet_planDiveSubtitle,
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  onPlanDive();
                },
              ),
              // The day at the site on one big-button screen (issue
              // #6052), on the devices that record.
              if (diveDayAvailable(caps))
                ListTile(
                  leading: const Icon(Icons.sailing),
                  title: Text(sheetContext.l10n.diveDay_title),
                  subtitle: Text(sheetContext.l10n.diveDay_addSheet_subtitle),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push(kDiveDayLocation);
                  },
                ),
              if (caps.diveComputerDownload)
                ListTile(
                  leading: const Icon(Icons.bluetooth),
                  title: Text(
                    sheetContext
                        .l10n
                        .diveLog_listPage_bottomSheet_importFromComputer,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/dive-computers');
                  },
                ),
              if (caps.ocrImport)
                ListTile(
                  leading: const Icon(Icons.document_scanner_outlined),
                  title: Text(
                    sheetContext.l10n.diveLog_listPage_bottomSheet_scanPaperLog,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/dives/scan');
                  },
                ),
              ListTile(
                leading: const Icon(Icons.fact_check),
                title: Text(
                  sheetContext
                      .l10n
                      .diveLog_listPage_bottomSheet_preDiveChecklist,
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.push('/pre-dive-sessions');
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}
