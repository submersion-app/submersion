import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/view_only_routes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_picker.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/divers/presentation/widgets/delete_diver_dialog.dart';
import 'package:submersion/features/divers/presentation/widgets/delete_diver_snackbar_text.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/widgets/diver_switcher_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/providers/document_providers.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';

final _log = LoggerService.forClass(DiverProfileHubPage);

class DiverProfileHubPage extends ConsumerWidget {
  const DiverProfileHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diverAsync = ref.watch(currentDiverProvider);
    final diverListAsync = ref.watch(diverListNotifierProvider);

    return diverAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, _) => Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.settings_section_diverProfile_title),
        ),
        body: Center(
          child: Text(context.l10n.settings_profile_error_loadingDiver),
        ),
      ),
      data: (diver) {
        if (diver == null) {
          return _buildNoDiverState(context);
        }

        final diverCount =
            diverListAsync.whenOrNull(data: (divers) => divers.length) ?? 1;

        return Scaffold(
          appBar: AppBar(
            title: Text(context.l10n.settings_section_diverProfile_title),
            actions: [
              if (diverCount > 1)
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'delete') {
                      await _showDeleteConfirmation(context, ref, diver);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        context.l10n.settings_profileHub_deleteDiver,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: ListView(
            children: [
              _buildActiveDiverCard(context, ref, diver),
              const SizedBox(height: 16),
              _buildSectionTilesCard(context, ref, diver),
              const SizedBox(height: 16),
              _buildManagementTilesCard(context, diver),
              const SizedBox(height: 32),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNoDiverState(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.settings_section_diverProfile_title),
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.person_add,
              size: 64,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.settings_profile_noDiverProfile,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.settings_profile_noDiverProfile_subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (offersLogbookChanges) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => context.push('/settings/diver-profile/new'),
                icon: const Icon(Icons.add),
                label: Text(context.l10n.settings_profileHub_addNewDiver),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _editPhoto(
    BuildContext context,
    WidgetRef ref,
    Diver diver,
  ) async {
    final result = await pickProfilePhoto(
      context: context,
      hasPhoto: diver.photo != null,
      allowContacts: false,
    );
    if (result == null) return;
    await ref
        .read(diverRepositoryProvider)
        .updateDiver(
          diver.copyWith(photo: result.removed ? null : result.bytes),
        );
  }

  Widget _buildActiveDiverCard(
    BuildContext context,
    WidgetRef ref,
    Diver diver,
  ) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Semantics(
                button: offersLogbookChanges,
                label: offersLogbookChanges
                    ? context.l10n.profilePhoto_sheet_title
                    : null,
                child: GestureDetector(
                  // Contacts hold buddies, not the diver using the app, so
                  // that source is deliberately not offered here.
                  onTap: offersLogbookChanges
                      ? () => _editPhoto(context, ref, diver)
                      : null,
                  child: Stack(
                    children: [
                      ProfileAvatar(
                        photo: diver.photo,
                        initials: diver.initials,
                        radius: 40,
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        textStyle: theme.textTheme.headlineMedium,
                      ),
                      if (offersLogbookChanges)
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: ExcludeSemantics(
                            child: CircleAvatar(
                              radius: 14,
                              backgroundColor: theme.colorScheme.primary,
                              child: Icon(
                                Icons.camera_alt,
                                size: 14,
                                color: theme.colorScheme.onPrimary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                diver.name,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Chip(
                label: Text(context.l10n.divers_detail_activeDiver),
                backgroundColor: theme.colorScheme.primaryContainer,
                side: BorderSide.none,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTilesCard(
    BuildContext context,
    WidgetRef ref,
    Diver diver,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            _buildSectionTile(
              context,
              icon: Icons.person,
              title: context.l10n.settings_profileHub_personalInfo,
              subtitle: _personalInfoSubtitle(diver),
              route: '/settings/diver-profile/personal',
            ),
            const Divider(height: 1),
            _buildSectionTile(
              context,
              icon: Icons.contact_phone,
              title: context.l10n.settings_profileHub_emergencyContacts,
              subtitle: _emergencyContactsSubtitle(context, diver),
              route: '/settings/diver-profile/emergency',
            ),
            const Divider(height: 1),
            _buildSectionTile(
              context,
              icon: Icons.emergency_outlined,
              title: context.l10n.safetyHub_emergencyCardLink,
              subtitle: context.l10n.safetyHub_emergencyCardLink_subtitle,
              route: '/settings/diver-profile/emergency-card',
            ),
            const Divider(height: 1),
            _buildSectionTile(
              context,
              icon: Icons.medical_information,
              title: context.l10n.settings_profileHub_medicalInfo,
              subtitle: _medicalInfoSubtitle(context, diver),
              route: '/settings/diver-profile/medical',
            ),
            const Divider(height: 1),
            // The near-miss log is the active diver's own safety record, so
            // it sits with the emergency and medical tiles (issue #3061).
            Consumer(
              builder: (context, ref, _) {
                // .value keeps the last count through a reload, as the
                // Documents tile does.
                final incidents = ref.watch(incidentsProvider).value;
                return _buildSectionTile(
                  context,
                  icon: Icons.flag_outlined,
                  title: context.l10n.safetyHub_incidentsLink,
                  subtitle: context.l10n.safetyHub_incidentsLink_count(
                    incidents?.length ?? 0,
                  ),
                  route: '/incidents',
                );
              },
            ),
            const Divider(height: 1),
            _buildSectionTile(
              context,
              icon: Icons.health_and_safety,
              title: context.l10n.settings_profileHub_insurance,
              subtitle: _insuranceSubtitle(context, ref, diver),
              // Insurance is a document now (issue #2613).
              route: '/documents?type=insurance',
            ),
            const Divider(height: 1),
            Consumer(
              builder: (context, ref, _) {
                final personal = ref
                    .watch(
                      documentsForOwnerProvider(const DocumentOwner.personal()),
                    )
                    // .value keeps the last count through a reload; a
                    // document change would otherwise flash "None yet".
                    .value;
                return _buildSectionTile(
                  context,
                  icon: Icons.folder_copy_outlined,
                  title: context.l10n.documents_profileHub_documents,
                  subtitle: context.l10n.documents_profileHub_documents_count(
                    personal?.length ?? 0,
                  ),
                  route: '/documents?owner=personal',
                );
              },
            ),
            const Divider(height: 1),
            _buildSectionTile(
              context,
              icon: Icons.history,
              title: context.l10n.divers_edit_priorExperienceSection,
              subtitle: _priorExperienceSubtitle(context, diver),
              route: '/settings/diver-profile/prior',
            ),
            const Divider(height: 1),
            Consumer(
              builder: (context, ref, _) {
                final latest = ref.watch(latestDiverWeightProvider).valueOrNull;
                final units = ref.watch(unitFormatterProvider);
                return _buildSectionTile(
                  context,
                  icon: Icons.monitor_weight,
                  title: context.l10n.diverProfile_bodyWeight_title,
                  subtitle: latest != null
                      ? units.formatWeight(latest.weightKg)
                      : context.l10n.diverProfile_bodyWeight_empty,
                  route: '/settings/diver-profile/body-weight',
                );
              },
            ),
            const Divider(height: 1),
            _buildSectionTile(
              context,
              icon: Icons.notes,
              title: context.l10n.settings_profileHub_notes,
              subtitle: _notesSubtitle(context, diver),
              route: '/settings/diver-profile/notes',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String route,
  }) {
    // In a view-only browser a tile whose page only edits still says what it
    // holds, and opens nothing.
    final opens = offersLogbookChanges || !viewOnlySeals(route);
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: opens ? const Icon(Icons.chevron_right) : null,
      onTap: opens ? () => context.push(route) : null,
    );
  }

  Widget _buildManagementTilesCard(BuildContext context, Diver diver) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                Icons.swap_horiz,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(context.l10n.settings_profileHub_switchDiver),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showDiverSwitcherSheet(context),
            ),
            if (offersLogbookChanges) ...[
              const Divider(height: 1),
              ListTile(
                leading: Icon(
                  Icons.person_add,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(context.l10n.settings_profileHub_addNewDiver),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/settings/diver-profile/new'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -- Subtitle logic --

  String _personalInfoSubtitle(Diver diver) {
    if (diver.email != null && diver.email!.isNotEmpty) {
      return diver.email!;
    }
    if (diver.phone != null && diver.phone!.isNotEmpty) {
      return diver.phone!;
    }
    return diver.name;
  }

  String _emergencyContactsSubtitle(BuildContext context, Diver diver) {
    int count = 0;
    if (diver.emergencyContact.isComplete) count++;
    if (diver.emergencyContact2.isComplete) count++;
    return context.l10n.settings_profileHub_emergencyContacts_count(count);
  }

  String _medicalInfoSubtitle(BuildContext context, Diver diver) {
    if (diver.bloodType != null && diver.bloodType!.isNotEmpty) {
      return diver.bloodType!;
    }
    if (diver.hasMedicalInfo) {
      return context.l10n.settings_profileHub_medicalInfo;
    }
    return context.l10n.settings_profileHub_medicalInfo_notSet;
  }

  String _insuranceSubtitle(BuildContext context, WidgetRef ref, Diver diver) {
    final insurance = diver.insurance;
    final provider = insurance.providerLabel;
    if (provider == null) {
      return context.l10n.settings_profileHub_insurance_notSet;
    }

    if (insurance.isExpired) {
      return '$provider - ${context.l10n.settings_profileHub_insurance_expired}';
    }

    if (insurance.expiryDate != null) {
      final formatted = ref
          .watch(unitFormatterProvider)
          .formatDate(insurance.expiryDate);
      return '$provider - $formatted';
    }

    return provider;
  }

  String _notesSubtitle(BuildContext context, Diver diver) {
    if (diver.notes.isEmpty) {
      return context.l10n.settings_profileHub_notes_notSet;
    }
    return markdownToPlainText(diver.notes).split('\n').first;
  }

  String _priorExperienceSubtitle(BuildContext context, Diver diver) {
    if (diver.priorDiveCount != null) {
      return '${diver.priorDiveCount} ${context.l10n.divers_edit_priorDivesLabel}';
    }
    if (diver.divingSince != null) {
      return context.l10n.insights_divingSince(diver.divingSince!.year);
    }
    return context.l10n.divers_edit_divingSinceNotSet;
  }

  Future<void> _showDeleteConfirmation(
    BuildContext context,
    WidgetRef ref,
    Diver diver,
  ) async {
    // The count only informs the confirmation; the delete keeps the gear
    // whether or not it could be read (issue #2852).
    var keptCount = 0;
    try {
      keptCount = await ref
          .read(diverRepositoryProvider)
          .keptEquipmentCount(diver.id);
    } catch (e, stackTrace) {
      _log.warning(
        'Could not count the gear a delete would keep',
        error: e,
        stackTrace: stackTrace,
      );
    }
    if (!context.mounted) return;
    final confirmed = await DeleteDiverDialog.show(
      context,
      diverName: diver.name,
      keptEquipmentCount: keptCount,
    );
    if (confirmed && context.mounted) {
      final result = await ref
          .read(diverListNotifierProvider.notifier)
          .deleteDiver(diver.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(deleteDiverSnackbarText(context.l10n, result)),
          ),
        );
      }
    }
  }
}
