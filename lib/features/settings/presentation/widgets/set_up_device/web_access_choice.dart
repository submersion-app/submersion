import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/page_reload.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/core/view_only/view_only_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "What can this browser do?", asked while a browser with no logbook is
/// connected (issue #4165).
///
/// It stands above the accounts because checking a server and signing in
/// already reach the store, and an answer is kept at once: a reload halfway
/// opens in the mode that was asked for. Once the logbook is here, only
/// Forget this device changes it.
class WebAccessChoice extends ConsumerWidget {
  const WebAccessChoice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.viewOnly_choice_question, style: theme.textTheme.titleMedium),
        RadioGroup<bool>(
          groupValue: ref.watch(viewOnlyProvider),
          onChanged: (viewOnly) {
            if (viewOnly != null) setViewOnly(ref, viewOnly);
          },
          child: Column(
            children: [
              RadioListTile<bool>(
                value: false,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.viewOnly_choice_edit),
                subtitle: Text(l10n.viewOnly_choice_editDetail),
              ),
              RadioListTile<bool>(
                value: true,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.viewOnly_title),
                subtitle: Text(l10n.viewOnly_choice_viewDetail),
              ),
            ],
          ),
        ),
        const SizedBox(height: Spacing.s8),
      ],
    );
  }
}

/// Keeps what this browser may do, and puts it in force: here at once, and in
/// the tabs already open by having them reload. They share the logbook, so
/// one left as it was would still offer to change it.
Future<void> setViewOnly(WidgetRef ref, bool viewOnly) async {
  final reloadOtherTabs = ref.read(otherTabsReloaderProvider);
  await ViewOnlyMode.instance.set(
    ref.read(sharedPreferencesProvider),
    viewOnly,
  );
  reloadOtherTabs();
}
