part of 'site_bulk_edit_page.dart';

/// Site types and tags: on all, off all or left as is, through the shared
/// membership editor, with Add opening a picker for more.
extension _SiteBulkEditClassification on _SiteBulkEditPageState {
  BulkMembershipLabels _membershipLabels() {
    final l10n = context.l10n;
    return BulkMembershipLabels(
      onAll: l10n.tags_bulk_onAll,
      onSome: l10n.tags_bulk_onSome,
      adding: l10n.tags_bulk_adding,
      removing: l10n.tags_bulk_removing,
      empty: l10n.diveSites_bulkEdit_membershipEmpty,
      add: l10n.common_action_add,
    );
  }

  Widget _typesEditor() => BulkMembershipEditor(
    key: const ValueKey('siteBulk_types'),
    title: context.l10n.diveSites_edit_typeTags_typesLabel,
    total: _editable.length,
    labels: _membershipLabels(),
    items: _typeMembers,
    counts: _typeCounts,
    onAdd: _addTypes,
    onChanged: (d) => _update(() => _typeDelta = d),
  );

  Widget _tagsEditor() => BulkMembershipEditor(
    key: const ValueKey('siteBulk_tags'),
    title: context.l10n.diveSites_edit_typeTags_tagsLabel,
    total: _editable.length,
    labels: _membershipLabels(),
    items: _tagMembers,
    counts: _tagCounts,
    onAdd: _addTags,
    onChanged: (d) => _update(() => _tagDelta = d),
  );

  /// Picks types to put on every site, as the site editor's chips do.
  void _addTypes() {
    var picked = <String>{};
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Consumer(
          builder: (ctx, ref, _) {
            final all = ref.watch(siteTypesProvider).value ?? const [];
            return AlertDialog(
              content: SingleChildScrollView(
                child: SiteTypeChips(
                  allTypes: all,
                  hiddenTypeIds: ref.watch(
                    hiddenBuiltInIdsProvider(BuiltInCatalog.siteTypes),
                  ),
                  selectedTypeIds: picked,
                  onTypesChanged: (ids) => setSt(() => picked = ids),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(ctx.l10n.common_action_cancel),
                ),
                FilledButton(
                  onPressed: () {
                    final l10n = context.l10n;
                    final have = _typeMembers.map((e) => e.id).toSet();
                    _update(() {
                      _typeMembers = [
                        ..._typeMembers,
                        for (final t in all)
                          if (picked.contains(t.id) && !have.contains(t.id))
                            BulkMembershipItem(
                              id: t.id,
                              label: t.localizedName(l10n),
                              icon: Icons.category_outlined,
                            ),
                      ];
                    });
                    Navigator.pop(ctx);
                  },
                  child: Text(ctx.l10n.common_action_add),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Picks tags to put on every site: typed, or browsed from the site tags.
  void _addTags() {
    var picked = <Tag>[];
    showDialog<void>(
      context: context,
      // Wraps the whole dialog, so the Browse action can restage `picked`.
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text(ctx.l10n.diveSites_edit_typeTags_tagsLabel),
          content: TagInputWidget(
            selectedTags: picked,
            scope: TagScope.sites,
            onTagsChanged: (t) => setSt(() => picked = t),
          ),
          actions: [
            TextButton(
              // `ctx` is inside the dialog route, so the picker opens above
              // the dialog (#1366).
              onPressed: () => showTagPickerSheet(
                context,
                selected: picked,
                scope: TagScope.sites,
                host: ctx,
                onPicked: (tags) => setSt(() => picked = tags),
              ),
              child: Text(ctx.l10n.tags_action_browse),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(ctx.l10n.common_action_cancel),
            ),
            FilledButton(
              onPressed: () {
                final have = _tagMembers.map((e) => e.id).toSet();
                _update(() {
                  _tagMembers = [
                    ..._tagMembers,
                    for (final t in picked)
                      if (!have.contains(t.id)) _tagItem(t),
                  ];
                });
                Navigator.pop(ctx);
              },
              child: Text(ctx.l10n.common_action_add),
            ),
          ],
        ),
      ),
    );
  }
}
