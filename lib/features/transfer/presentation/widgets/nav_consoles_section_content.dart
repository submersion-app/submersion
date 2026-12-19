import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/seacraft_enc/presentation/pages/enc_download_page.dart';
import 'package:submersion/features/transfer/presentation/widgets/transfer_list_content.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Transfer's Navigation consoles section: underwater navigation consoles
/// that record a route rather than a dive, so libdivecomputer does not know
/// them and each has a download of its own (issue #5586). One card per
/// console; the Seacraft ENC is the first.
class NavConsolesSectionContent extends StatelessWidget {
  const NavConsolesSectionContent({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          transferSectionHeader(
            context,
            l10n.transfer_section_navConsolesTitle,
          ),
          const SizedBox(height: Spacing.s8),
          Card(
            child: ListTile(
              key: const ValueKey('transfer-enc-download'),
              leading: const Icon(Icons.route),
              title: Text(l10n.transfer_navConsoles_seacraftEncTitle),
              subtitle: Text(l10n.transfer_navConsoles_seacraftEncSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                if (!demoSealGuard(
                  context,
                  DemoSealedFeature.diveComputerDownload,
                )) {
                  return;
                }
                openEncDownloadPage(context);
              },
            ),
          ),
        ],
      ),
    );
  }
}
