import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certification_agencies/data/services/custom_agency_merger.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Tells the diver that their custom agency is now built in (issue #1648)
/// and, for its owner, offers to fold it into the built-in [target].
class AgencyMergeBanner extends ConsumerStatefulWidget {
  const AgencyMergeBanner({
    super.key,
    required this.custom,
    required this.target,
    required this.canMerge,
  });

  final CustomCertificationAgency custom;
  final CertificationAgency target;

  /// Only the owner may merge; another diver sees the notice alone.
  final bool canMerge;

  @override
  ConsumerState<AgencyMergeBanner> createState() => _AgencyMergeBannerState();
}

class _AgencyMergeBannerState extends ConsumerState<AgencyMergeBanner> {
  /// Set while a merge is being confirmed or run, so a second tap cannot
  /// stack a second confirmation whose pop would close the first.
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = widget.target.displayName;
    return Card(
      margin: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s8,
      ),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.verified_outlined,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: Spacing.s12),
                Expanded(
                  child: Text(
                    l10n.certificationAgencies_merge_banner(name),
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (widget.canMerge) ...[
              const SizedBox(height: Spacing.s12),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: _busy ? null : _merge,
                  child: Text(l10n.certificationAgencies_merge_action(name)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _merge() async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final merger = ref.read(customAgencyMergerProvider);
    try {
      final custom = widget.custom;
      final preview = await merger.preview(custom.id);
      final divers = await ref.read(allDiversProvider.future);
      // Read before the dialog: the banner may leave the tree while it is
      // open, and its ref goes with it.
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (!mounted || diverId == null) return;
      final names = {for (final d in divers) d.id: d.name};
      final others = [
        for (final id in preview.otherDiverIds(ownerId: custom.diverId))
          names[id] ?? id,
      ];
      final confirmed = await _confirm(l10n, preview, others);
      if (!confirmed || !mounted) return;
      await merger.merge(custom.id, widget.target, actingDiverId: diverId);
      // The custom agency is gone; its page has nothing left to show.
      await navigator.maybePop();
    } catch (_) {
      // Logged by the merger; tell the diver it did not happen.
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.common_error_tryAgain)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(
    AppLocalizations l10n,
    AgencyMergePreview preview,
    List<String> others,
  ) async {
    final name = widget.target.displayName;
    final parts = [
      if (preview.certifications > 0)
        l10n.certificationAgencies_usage_certifications(preview.certifications),
      if (preview.courses > 0)
        l10n.certificationAgencies_usage_courses(preview.courses),
    ];
    final body = switch (parts) {
      [] => l10n.certificationAgencies_merge_bodyUnused(name),
      [final only] => l10n.certificationAgencies_merge_body(only, name),
      [final first, final second, ...] => l10n.certificationAgencies_merge_body(
        l10n.certificationAgencies_usage_and(first, second),
        name,
      ),
    };
    final separator = l10n.certificationAgencies_merge_othersSeparator;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.certificationAgencies_merge_title(name)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(body),
            if (preview.levels > 0) ...[
              const SizedBox(height: Spacing.s12),
              Text(
                l10n.certificationAgencies_merge_levels(preview.levels, name),
              ),
            ],
            if (others.isNotEmpty) ...[
              const SizedBox(height: Spacing.s12),
              Text(
                l10n.certificationAgencies_merge_others(others.join(separator)),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.certificationAgencies_merge_confirm),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}
