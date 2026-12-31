import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_classification_sitting.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_dive_types_field.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_sitting_load_on_open.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/edit_sections/site_type_chips.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The site's types and the dive types it adds to a dive, edited on the
/// Location card, which shows them (issue #5693).
class SiteTypesRows extends ConsumerStatefulWidget {
  const SiteTypesRows({super.key, required this.session});

  final EditSession<DiveSite> session;

  @override
  ConsumerState<SiteTypesRows> createState() => _SiteTypesRowsState();
}

class _SiteTypesRowsState extends ConsumerState<SiteTypesRows>
    with SiteSittingLoadOnOpen<SiteTypesRows> {
  @override
  EditSession<DiveSite> sittingOf(SiteTypesRows widget) => widget.session;

  /// The site's types afresh unless the diver has changed them.
  @override
  Future<void> loadSitting(EditSession<DiveSite> session) =>
      siteTypesList.load(session);

  /// Holds [ids] as the site's types, each as [allTypes] has it.
  void _setTypes(Set<String> ids, List<SiteTypeEntity> allTypes) {
    final byId = {
      for (final t in [...?siteTypesList.current(widget.session), ...allTypes])
        t.id: t,
    };
    siteTypesList.set(widget.session, [for (final id in ids) ?byId[id]]);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // The types once read; until then a spinner, or Try again.
        if (sittingListPending(siteTypesList) case final pending?)
          pending
        else if (siteTypesList.current(session) case final types?)
          ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              final all = ref.watch(siteTypesProvider).value ?? const [];
              final current = siteTypesList.current(session) ?? types;
              return SiteTypeChips(
                allTypes: all,
                hiddenTypeIds: ref.watch(
                  hiddenBuiltInIdsProvider(BuiltInCatalog.siteTypes),
                ),
                keepTypeIds: {
                  for (final t in siteTypesList.loaded(session) ?? types) t.id,
                },
                selectedTypeIds: {for (final t in current) t.id},
                onTypesChanged: (ids) => _setTypes(ids, all),
                // Created there exist at once, and outlive a cancelled
                // sitting, as a type made from the form's link does.
                onManageTypes: () => context.push('/site-types'),
              );
            },
          ),
        // What the site adds to a dive it is assigned to (issue #2026).
        SiteDiveTypesField(session: session),
      ],
    );
  }
}
