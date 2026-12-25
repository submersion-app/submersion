import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';

/// Summary widget shown when no certification is selected.
class CertificationSummaryWidget extends ConsumerWidget {
  const CertificationSummaryWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final certificationsAsync = ref.watch(certificationListNotifierProvider);

    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(context),
            const SizedBox(height: 24),
            certificationsAsync.when(
              data: (certs) => _buildOverview(context, certs),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) =>
                  Center(child: Text('${context.l10n.common_label_error}: $e')),
            ),
            if (offersLogbookChanges) ...[
              const SizedBox(height: 24),
              _buildQuickActions(context),
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.card_membership,
              size: 32,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Text(
              context.l10n.certifications_summary_header_title,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          context.l10n.certifications_summary_header_subtitle,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildOverview(BuildContext context, List<Certification> certs) {
    int expiredCount = 0;
    int expiringSoonCount = 0;
    int validCount = 0;
    int inactiveCount = 0;
    // Archived and superseded cards count only as inactive (issue #5601).
    final superseding = supersedingCertifications(certs);

    for (final cert in certs) {
      if (certificationActivity(cert, superseding) !=
          CertificationActivity.active) {
        inactiveCount++;
      } else if (cert.isExpired) {
        expiredCount++;
      } else if (cert.expiresWithin(90)) {
        expiringSoonCount++;
      } else {
        validCount++;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.certifications_summary_overview_title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _buildStatCard(
              context,
              icon: Icons.card_membership,
              value: '${certs.length}',
              label: context.l10n.certifications_summary_stat_total,
              color: Colors.blue,
            ),
            _buildStatCard(
              context,
              icon: Icons.check_circle,
              value: '$validCount',
              label: context.l10n.certifications_summary_stat_valid,
              color: Colors.green,
            ),
            if (expiringSoonCount > 0)
              _buildStatCard(
                context,
                icon: Icons.schedule,
                value: '$expiringSoonCount',
                label: context.l10n.certifications_summary_stat_expiringSoon,
                color: Colors.orange,
              ),
            if (expiredCount > 0)
              _buildStatCard(
                context,
                icon: Icons.warning,
                value: '$expiredCount',
                label: context.l10n.certifications_summary_stat_expired,
                color: Colors.red,
              ),
            if (inactiveCount > 0)
              _buildStatCard(
                context,
                icon: Icons.inventory_2_outlined,
                value: '$inactiveCount',
                label: context.l10n.certifications_summary_stat_inactive,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
          ],
        ),
        if (certs.isNotEmpty) ...[
          const SizedBox(height: 24),
          _buildCertListPreview(context, certs),
        ],
      ],
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Semantics(
      label: '$label: $value',
      child: SizedBox(
        width: 120,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCertListPreview(
    BuildContext context,
    List<Certification> certs,
  ) {
    final previewCerts = certs.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.certifications_summary_recentTitle,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: previewCerts.map((cert) {
              return ListTile(
                leading: AgencyLogoTile(
                  agency: context.certificationCatalog.agency(cert.agency),
                  width: 40,
                  height: 40,
                  radius: Radii.r8,
                  badgeFontSize: 10,
                ),
                title: Text(
                  certificationTitleL10n(
                    cert,
                    context.l10n,
                    catalog: context.certificationCatalog,
                  ),
                ),
                subtitle: Text(
                  certificationAgencyAndLevelL10n(
                    cert,
                    context.l10n,
                    catalog: context.certificationCatalog,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  final state = GoRouterState.of(context);
                  final currentPath = state.uri.path;
                  context.go('$currentPath?selected=${cert.id}');
                },
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.certifications_summary_quickActions_title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: () {
                final state = GoRouterState.of(context);
                final currentPath = state.uri.path;
                context.go('$currentPath?mode=new');
              },
              icon: const Icon(Icons.add_card),
              label: Text(context.l10n.certifications_summary_quickActions_add),
            ),
          ],
        ),
      ],
    );
  }
}
