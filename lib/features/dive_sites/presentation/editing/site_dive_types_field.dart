import 'package:flutter/material.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/utils/dive_type_autofill.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_classification_sitting.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_reader_sitting.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_overline.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// "Dive types here" on the site's Location card (issues #2026, #5693).
///
/// A site that follows its types shows what they add under the diver's
/// mapping, live as the sitting's types change, with a way to choose its
/// own. A site with its own list shows the dive types as chips, and a way
/// back to following. A library reader sees the list but cannot change it.
class SiteDiveTypesField extends ConsumerWidget {
  const SiteDiveTypesField({super.key, required this.session});

  final EditSession<DiveSite> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final loaded = ref.watch(diveTypesProvider).value;
    final diveTypes = loaded ?? const <DiveTypeEntity>[];
    // Null while the mapping loads or when it fails: what the site's types
    // add is unknown then, so nothing is said or offered from it.
    final links = ref.watch(siteTypeDiveTypeLinksProvider).value;
    final hidden = ref.watch(
      hiddenBuiltInIdsProvider(BuiltInCatalog.diveTypes),
    );
    final readOnly = isReaderSitting(session);

    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final own = session.valueOf(siteDiveTypeIdsField);
        // Until the site's types are read there is nothing true to say
        // about what they add, nor to start an own list from.
        final siteTypes = siteTypesList.current(session);
        final known = siteTypes != null && links != null;
        final fromTypes = resolveSiteDiveTypeIds(
          siteDiveTypeIds: null,
          siteTypes: siteTypes ?? const [],
          diveTypes: diveTypes,
          links: links ?? const [],
        );
        void setOwn(Iterable<String> ids) {
          final wanted = ids.toSet();
          final known = {for (final t in diveTypes) t.id};
          session.set(siteDiveTypeIdsField, [
            // Ids this diver cannot see (another library member's custom
            // types) stay as they are: only the owner of those can drop them.
            for (final id in own ?? const <String>[])
              if (!known.contains(id)) id,
            for (final t in diveTypes)
              if (wanted.contains(t.id)) t.id,
          ]);
        }

        final muted = theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormOverline(
              label: l10n.diveSites_diveTypesHere,
              actions: [
                // Choosing waits for the dive types, the site's types and
                // the mapping: before then it would store a list that
                // misses what they add. Going back to following needs none.
                if (!readOnly && own == null && loaded != null && known)
                  FormOverlineAction(
                    label: l10n.diveSites_diveTypesChooseForSite,
                    icon: Icons.edit_outlined,
                    onPressed: () => setOwn(fromTypes),
                  ),
                if (!readOnly && own != null)
                  FormOverlineAction(
                    label: l10n.diveSites_diveTypesUseDefaults,
                    icon: Icons.undo,
                    onPressed: () => session.set(siteDiveTypeIdsField, null),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                FormStyle.rowInset,
                Spacing.s6,
                FormStyle.rowInset,
                Spacing.s12,
              ),
              // Nothing true to say until what it names has been read.
              child: (own == null && !known) || (own != null && loaded == null)
                  ? const SizedBox.shrink()
                  : own == null
                  ? Text(
                      fromTypes.isEmpty
                          ? l10n.diveSites_diveTypesNoneFromSiteTypes
                          : l10n.diveSites_diveTypesFromSiteTypes(
                              _names(diveTypes, fromTypes, l10n),
                            ),
                      style: muted,
                    )
                  : _ownList(
                      context,
                      diveTypes: diveTypes,
                      hidden: hidden,
                      own: own,
                      readOnly: readOnly,
                      onChanged: setOwn,
                      muted: muted,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _ownList(
    BuildContext context, {
    required List<DiveTypeEntity> diveTypes,
    required Set<String> hidden,
    required List<String> own,
    required bool readOnly,
    required ValueChanged<Iterable<String>> onChanged,
    required TextStyle? muted,
  }) {
    final l10n = context.l10n;
    final selected = own.toSet();
    // A hidden type stays offered while it is on the list, so it can be
    // taken off; ids the diver no longer has are not shown at all.
    final shown = [
      for (final t in diveTypes)
        if (!hidden.contains(t.id) || selected.contains(t.id)) t,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!diveTypes.any((t) => selected.contains(t.id)))
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.s8),
            child: Text(l10n.diveSites_diveTypesNoneFromSite, style: muted),
          ),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            for (final type in shown)
              FilterChip(
                label: Text(
                  hidden.contains(type.id)
                      ? l10n.siteTypes_mappingSheet_hiddenType(
                          type.localizedName(l10n),
                        )
                      : type.localizedName(l10n),
                ),
                selected: selected.contains(type.id),
                onSelected: readOnly
                    ? null
                    : (on) => onChanged(
                        on
                            ? {...selected, type.id}
                            : selected.difference({type.id}),
                      ),
              ),
          ],
        ),
      ],
    );
  }

  static String _names(
    List<DiveTypeEntity> diveTypes,
    List<String> ids,
    AppLocalizations l10n,
  ) {
    final wanted = ids.toSet();
    return [
      for (final t in diveTypes)
        if (wanted.contains(t.id)) t.localizedName(l10n),
    ].join(', ');
  }
}
