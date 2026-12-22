import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/page_reload.dart';
import 'package:submersion/core/platform/web_database_status.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Reload page, shown under a sync error once the browser's database engine
/// stopped working in this page (issue #5174). Retrying in the same page
/// fails the same way, so this is the way on: it reloads this tab and asks
/// the site's other tabs to reload too. Nothing at all while the database
/// works, and so never on a native build.
class DatabaseStoppedReloadButton extends ConsumerWidget {
  const DatabaseStoppedReloadButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webDatabaseStoppedProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s12),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.tonalIcon(
          onPressed: ref.read(pageReloaderProvider),
          icon: const Icon(Icons.refresh),
          label: Text(context.l10n.settings_cloudSync_reloadPage),
        ),
      ),
    );
  }
}
