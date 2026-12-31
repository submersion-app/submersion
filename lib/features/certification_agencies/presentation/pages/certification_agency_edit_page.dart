import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/certification_agencies/domain/built_in_match.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_level.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/iart_course_category.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/tdi_course_category.dart';
import 'package:submersion/features/certification_agencies/presentation/vdst_course_category.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_plate.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_merge_banner.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_swatch.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/certification_delete_dialogs.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/certification_level_dialog.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/custom_agency_dialog.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/fab_clearance.dart';

/// One agency's certifications (issue #690). Built-in rungs are read-only;
/// the viewer's own custom rungs can be reordered, edited and deleted. The
/// owner of a custom agency edits its name, colour and sharing from the app
/// bar; another diver's shared agency is read-only.
class CertificationAgencyEditPage extends ConsumerWidget {
  const CertificationAgencyEditPage({super.key, required this.agencyId});

  /// A built-in enum name or a custom agency id.
  final String agencyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final catalog = ref.watch(certificationCatalogSyncProvider);
    final entry = catalog.agency(agencyId);
    final ownsAgency = catalog.canEditAgency(agencyId);
    // Certifications can be added to a built-in agency or to one's own; a
    // custom agency's levels belong to its owner.
    final canAdd = entry.isBuiltIn || ownsAgency;
    final custom = entry.custom;
    // A custom agency named like a built-in from issue #1648 can be folded
    // into it.
    final match = custom == null ? null : builtInMatching(custom.name);

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.localizedName(l10n)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
          tooltip: l10n.common_action_back,
        ),
        actions: [
          if (ownsAgency && custom != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: l10n.common_action_edit,
              onPressed: () =>
                  showCustomAgencyDialog(context, existing: custom),
            ),
        ],
      ),
      body: ListView(
        padding: kFabListPadding,
        children: [
          _AgencyHeader(entry: entry),
          if (custom != null && match != null)
            AgencyMergeBanner(
              custom: custom,
              target: match,
              canMerge: ownsAgency,
            ),
          if (entry.isBuiltIn)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.certificationAgencies_editor_builtInHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          // TDI and IART each group their own course names into their own
          // categories on their own websites, not into a progression/
          // specialties split (issues #3072, #3357). Display-only: the
          // stored value and the ladder/specialty split behind
          // ladderFor/specialtiesFor are unaffected. VDST keeps its ladder
          // as Progression and groups only its other courses (issue #5735).
          if (agencyId == CertificationAgency.tdi.name)
            ..._tdiLevelSections(l10n, catalog)
          else if (agencyId == CertificationAgency.iart.name)
            ..._iartLevelSections(l10n, catalog)
          else if (agencyId == CertificationAgency.vdst.name)
            ..._vdstLevelSections(l10n, catalog)
          else ...[
            _LevelSection(
              title: l10n.certifications_edit_group_progression,
              agencyId: agencyId,
              catalog: catalog,
              levels: catalog.ladderFor(agencyId),
              reorderable: true,
            ),
            _LevelSection(
              title: l10n.certifications_edit_group_specialties,
              agencyId: agencyId,
              catalog: catalog,
              levels: catalog.specialtiesFor(agencyId),
              reorderable: false,
            ),
          ],
          if (canAdd)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(
                    l10n.certificationAgencies_editor_addCertification,
                  ),
                  onPressed: () =>
                      showCertificationLevelDialog(context, agencyId: agencyId),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// TDI's ladder and specialties, as five section widgets grouped by course
/// category instead of the generic progression/specialties split (issue
/// #3072). Delegates to [_levelSectionsByCategory]; see its comment for why
/// the uncategorized catch-all is split by progression flag rather than
/// shown as a single Specialties group.
List<Widget> _tdiLevelSections(
  AppLocalizations l10n,
  CertificationCatalog catalog,
) => _levelSectionsByCategory(
  categories: TdiCourseCategory.values,
  grouped: groupTdiCatalog(catalog),
  categoryLabel: (c) => c.label(l10n),
  agencyId: CertificationAgency.tdi.name,
  catalog: catalog,
  l10n: l10n,
);

/// IART's ladder and specialties, as section widgets grouped by course
/// category instead of the generic progression/specialties split (issue
/// #3357). Delegates to [_levelSectionsByCategory]; see its comment for why
/// the uncategorized catch-all is split by progression flag rather than
/// shown as a single Specialties group.
List<Widget> _iartLevelSections(
  AppLocalizations l10n,
  CertificationCatalog catalog,
) => _levelSectionsByCategory(
  categories: IartCourseCategory.values,
  grouped: groupIartCatalog(catalog),
  categoryLabel: (c) => c.label(l10n),
  agencyId: CertificationAgency.iart.name,
  catalog: catalog,
  l10n: l10n,
);

/// VDST's ladder as the usual Progression section, then its other courses
/// grouped by course category instead of one Specialties section (issue
/// #5735). The ladder stays one reorderable section, so a diver's own VDST
/// rung can be dragged among the DTSA grades; a custom specialty lands in
/// the Specialties catch-all of [_levelSectionsByCategory].
List<Widget> _vdstLevelSections(
  AppLocalizations l10n,
  CertificationCatalog catalog,
) {
  final agencyId = CertificationAgency.vdst.name;
  return [
    _LevelSection(
      title: l10n.certifications_edit_group_progression,
      agencyId: agencyId,
      catalog: catalog,
      levels: catalog.ladderFor(agencyId),
      reorderable: true,
    ),
    ..._levelSectionsByCategory(
      categories: VdstCourseCategory.values,
      grouped: groupVdstSpecialties(catalog),
      categoryLabel: (c) => c.label(l10n),
      agencyId: agencyId,
      catalog: catalog,
      l10n: l10n,
    ),
  ];
}

/// Shared shape behind [_tdiLevelSections], [_iartLevelSections] and the
/// specialties of [_vdstLevelSections]: one
/// section per non-empty category, in order, then a diver's own custom
/// level under this agency -- which [grouped] never assigns a category,
/// since the category map keys off entry.builtIn -- split into a
/// Progression or Specialties catch-all by its own progression flag so a
/// draggable custom rung keeps working. Every category section holds only
/// built-in courses, so none of them is ever reorderable, same as every
/// other agency's non-ladder sections. Reordering only persists for
/// progression-type custom entries (CertificationCatalog.ladderFor sorts
/// them by sortOrder; specialtiesFor always sorts alphabetically), so the
/// catch-all is split the same way every other agency splits its own
/// Progression/Specialties, rather than offering a drag handle that
/// silently does nothing for a specialty-type entry.
List<Widget> _levelSectionsByCategory<C>({
  required Iterable<C> categories,
  required ({
    Map<C, List<LevelEntry>> byCategory,
    List<LevelEntry> uncategorized,
  })
  grouped,
  required String Function(C category) categoryLabel,
  required String agencyId,
  required CertificationCatalog catalog,
  required AppLocalizations l10n,
}) {
  final uncategorizedProgression = [
    for (final l in grouped.uncategorized)
      if (l.isProgression) l,
  ];
  final uncategorizedSpecialties = [
    for (final l in grouped.uncategorized)
      if (!l.isProgression) l,
  ];
  return [
    for (final category in categories)
      if (grouped.byCategory[category] case final entries?
          when entries.isNotEmpty)
        _LevelSection(
          title: categoryLabel(category),
          agencyId: agencyId,
          catalog: catalog,
          levels: entries,
          reorderable: false,
        ),
    if (uncategorizedProgression.isNotEmpty)
      _LevelSection(
        title: l10n.certifications_edit_group_progression,
        agencyId: agencyId,
        catalog: catalog,
        levels: uncategorizedProgression,
        reorderable: true,
      ),
    if (uncategorizedSpecialties.isNotEmpty)
      _LevelSection(
        title: l10n.certifications_edit_group_specialties,
        agencyId: agencyId,
        catalog: catalog,
        levels: uncategorizedSpecialties,
        reorderable: false,
      ),
  ];
}

/// The agency's card gradient with its name: the live preview of a custom
/// agency's colour, or a built-in agency's logo on a white plate
/// (issue #5349).
class _AgencyHeader extends StatelessWidget {
  const _AgencyHeader({required this.entry});

  final AgencyEntry entry;

  @override
  Widget build(BuildContext context) {
    final builtIn = entry.builtIn;
    final hasLogo = builtIn?.logoAsset != null;
    final dot = AgencySwatch(
      primary: Colors.white.withValues(alpha: 0.9),
      secondary: Colors.white.withValues(alpha: 0.6),
      size: 20,
    );
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [entry.primaryColor, entry.secondaryColor],
        ),
      ),
      child: Row(
        children: [
          // A built-in shows its logo on a white plate, as the e-card does
          // (issue #5349); a custom agency keeps the white dot. The name
          // beside it is what screen readers hear.
          if (hasLogo)
            AgencyLogoPlate(agency: builtIn!, fallback: dot)
          else
            dot,
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              entry.localizedName(context.l10n),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelSection extends ConsumerWidget {
  const _LevelSection({
    required this.title,
    required this.agencyId,
    required this.catalog,
    required this.levels,
    required this.reorderable,
  });

  final String title;
  final String agencyId;
  final CertificationCatalog catalog;
  final List<LevelEntry> levels;
  final bool reorderable;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    CustomCertificationLevel level,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.common_error_tryAgain;
    final repo = ref.read(customCertificationRepositoryProvider);
    try {
      // A certification in use is refused up front, not after a
      // confirmation; the delete checks again in case that changes.
      final used = await repo.usage(level.id);
      if (!context.mounted) return;
      if (used.isUsed) {
        await showCertificationDeleteRefusal(context, used);
        return;
      }
      if (!await confirmCertificationDelete(context, level.name)) return;
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (diverId == null) return;
      final refused = await repo.deleteLevel(level.id, actingDiverId: diverId);
      if (refused != null && context.mounted) {
        await showCertificationDeleteRefusal(context, refused);
      }
    } catch (_) {
      // Logged by the repository; tell the diver it did not happen.
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> _reorder(
    BuildContext context,
    WidgetRef ref,
    List<String> ids,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.common_error_tryAgain;
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (diverId == null) return;
      await ref
          .read(customCertificationRepositoryProvider)
          .reorderProgression(agencyId, ids, actingDiverId: diverId);
    } catch (_) {
      // The order on screen comes from the catalog, which did not change.
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Widget _ownTile(
    BuildContext context,
    WidgetRef ref,
    CustomCertificationLevel level, {
    Widget? leading,
  }) {
    final l10n = context.l10n;
    return ListTile(
      key: ValueKey('level-${level.id}'),
      leading: leading,
      title: Text(level.name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: l10n.common_action_edit,
            onPressed: () => showCertificationLevelDialog(
              context,
              agencyId: agencyId,
              existing: level,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: l10n.common_action_delete,
            onPressed: () => _delete(context, ref, level),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final builtIn = levels.where((l) => l.isBuiltIn).toList();
    final own = [
      for (final l in levels)
        if (l.custom != null && catalog.canEditLevel(l.id)) l.custom!,
    ];
    final others = levels
        .where((l) => l.custom != null && !catalog.canEditLevel(l.id))
        .toList();
    if (builtIn.isEmpty && own.isEmpty && others.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        for (final l in builtIn)
          ListTile(enabled: false, title: Text(l.localizedName(l10n))),
        if (reorderable && own.length > 1)
          ReorderableListView(
            onReorderStart: AppHaptics.of(context).reorderLifted,
            onReorderEnd: AppHaptics.of(context).reorderDropped,

            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (oldIndex, newIndex) {
              final ids = [for (final l in own) l.id];
              ids.insert(newIndex, ids.removeAt(oldIndex));
              _reorder(context, ref, ids);
            },
            children: [
              for (var i = 0; i < own.length; i++)
                _ownTile(
                  context,
                  ref,
                  own[i],
                  leading: ReorderableDragStartListener(
                    index: i,
                    child: const Icon(Icons.drag_handle),
                  ),
                ),
            ],
          )
        else
          for (final l in own) _ownTile(context, ref, l),
        for (final l in others) ListTile(title: Text(l.localizedName(l10n))),
      ],
    );
  }
}
