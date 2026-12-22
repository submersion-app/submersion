part of 'site_bulk_edit_page.dart';

/// Save: the request the switched-on rows make, the confirmation that names
/// each change, the write, and the Undo SnackBar.
extension _SiteBulkEditSave on _SiteBulkEditPageState {
  /// The text of [f], or null when blank, which clears the field.
  String? _textValue(_Field f) {
    final text = _text[f]!.text.trim();
    return text.isEmpty ? null : text;
  }

  SiteMethodsOp? _methodsOp(_Field f) {
    if (!_enabled.contains(f)) return null;
    final entry = f == _Field.entry;
    final picked = entry ? _entryPicked : _exitPicked;
    final mode = entry ? _entryMode : _exitMode;
    // Adding or removing nothing changes nothing; replacing with nothing
    // clears.
    if (picked.isEmpty && mode != SiteMethodsMode.replace) return null;
    return SiteMethodsOp(
      mode: mode,
      methods: [
        for (final m in EntryMethod.values)
          if (picked.contains(m)) m,
      ],
    );
  }

  SiteBulkEditRequest _request() {
    Value<String?> text(_Field f) =>
        _enabled.contains(f) ? Value(_textValue(f)) : const Value.absent();
    return SiteBulkEditRequest(
      siteIds: _editable,
      scalars: DiveSitesCompanion(
        country: text(_Field.country),
        region: text(_Field.region),
        city: text(_Field.city),
        island: text(_Field.island),
        bodyOfWater: text(_Field.bodyOfWater),
        waterType: _enabled.contains(_Field.waterType)
            ? Value(_waterType?.name)
            : const Value.absent(),
        difficulty: _enabled.contains(_Field.difficulty)
            ? Value(_difficulty?.name)
            : const Value.absent(),
      ),
      countryChanged: _enabled.contains(_Field.country),
      entryMethods: _methodsOp(_Field.entry),
      exitMethods: _methodsOp(_Field.exit),
      tags: _tagDelta,
      types: _typeDelta,
    );
  }

  /// One line per switched-on field, in the page's order.
  List<String> _changeLines() {
    final l10n = context.l10n;
    String line(_Field f, String? value) => value == null
        ? l10n.diveSites_bulkEdit_clearField(_label(f))
        : l10n.diveSites_bulkEdit_setField(_label(f), value);
    return [
      for (final f in _textFields)
        if (_enabled.contains(f)) line(f, _textValue(f)),
      if (_enabled.contains(_Field.waterType))
        line(_Field.waterType, _waterType?.localizedName(l10n)),
      if (_enabled.contains(_Field.difficulty))
        line(_Field.difficulty, _difficulty?.localizedName(l10n)),
      for (final f in [_Field.entry, _Field.exit])
        if (_methodsOp(f) case final op?)
          op.methods.isEmpty
              ? l10n.diveSites_bulkEdit_clearField(_label(f))
              : _methodsLine(f, op),
    ];
  }

  String _methodsLine(_Field f, SiteMethodsOp op) {
    final l10n = context.l10n;
    final names = op.methods.map((m) => m.localizedName(l10n)).join(', ');
    return switch (op.mode) {
      SiteMethodsMode.add => l10n.diveSites_bulkEdit_methodsAdd(
        names,
        _label(f),
      ),
      SiteMethodsMode.remove => l10n.diveSites_bulkEdit_methodsRemove(
        names,
        _label(f),
      ),
      SiteMethodsMode.replace => l10n.diveSites_bulkEdit_setField(
        _label(f),
        names,
      ),
    };
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final req = _request();
    final messenger = ScaffoldMessenger.of(context);
    if (req.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.diveSites_bulkEdit_nothingToSave)),
      );
      return;
    }
    if (!await _confirm(req)) return;
    if (!mounted) return;
    final service = ref.read(bulkSiteEditServiceProvider);
    // Read now: the snackbar's Undo can outlive the page.
    final ruleUndo = ref.read(ruleUndoServiceProvider);
    final actingDiverId = _actingDiverId;
    _update(() => _saving = true);
    try {
      // The diver's after-edit rules (#4411), checked before the write so
      // they act only on sites the edit makes newly match. Never throws.
      final rulesAfterEdit = await captureRulesAfterEdit(
        context,
        ref,
        subject: RuleSubject.sites,
        ids: widget.siteIds.toSet(),
      );
      final snapshot = await service.apply(req, actingDiverId: actingDiverId);
      // Its outcome joins this page's own snackbar.
      final rulesRun = await rulesAfterEdit.run();
      // The page may be gone by now; the edit is saved either way, so the
      // SnackBar and its Undo go through the messenger captured above.
      if (mounted) {
        _update(() => _saving = false);
        if (context.canPop()) {
          context.pop(true);
        } else {
          context.go('/sites');
        }
      }
      final changed = snapshot.changedSiteCount;
      final rulesLine = rulesAfterEdit.bulkLine(rulesRun);
      final ruleRunId = rulesRun.result?.runId;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            [l10n.diveSites_bulkEdit_done(changed), ?rulesLine].join('\n'),
          ),
          // With an action a SnackBar would otherwise wait for a tap (#406).
          persist: false,
          // Nothing to undo when every site already held the values and no
          // rule changed one; rules that failed changed nothing either.
          action: changed == 0 && ruleRunId == null
              ? null
              : SnackBarAction(
                  label: l10n.diveSites_list_bulkDelete_undo,
                  onPressed: () => _undo(
                    service,
                    snapshot,
                    actingDiverId,
                    messenger,
                    // The Undo has gone with its snackbar: the message
                    // names what failed, not a save to try again.
                    l10n.diveSites_bulkEdit_undoFailed,
                    ruleUndo: ruleUndo,
                    ruleRunId: ruleRunId,
                  ),
                ),
        ),
      );
    } catch (e, stackTrace) {
      _SiteBulkEditPageState._log.error(
        'Bulk site edit failed',
        error: e,
        stackTrace: stackTrace,
      );
      // Said even when the page is gone, as a saved edit is.
      if (mounted) _update(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.diveSites_bulkEdit_failed)),
      );
    }
  }

  /// Undo from the SnackBar, after the page has gone: a failure is said,
  /// never swallowed. The after-edit rules' run [ruleRunId] is undone
  /// first (#4411): the edit's undo writes back each site's earlier copy.
  static Future<void> _undo(
    BulkSiteEditService service,
    SiteBulkEditSnapshot snapshot,
    String? actingDiverId,
    ScaffoldMessengerState messenger,
    String failed, {
    required RuleUndoService ruleUndo,
    required String? ruleRunId,
  }) async {
    try {
      await undoRulesThenEdit(
        rules: ruleUndo,
        runId: ruleRunId,
        undoEdit: () => service.undo(snapshot, actingDiverId: actingDiverId),
      );
    } catch (e, stackTrace) {
      _SiteBulkEditPageState._log.error(
        'Undo of bulk site edit failed',
        error: e,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<bool> _confirm(SiteBulkEditRequest req) async {
    final l10n = context.l10n;
    final lines = _changeLines();
    final sections = summarizeBulkMembership([
      (
        title: l10n.diveSites_edit_typeTags_typesLabel,
        delta: req.types,
        members: _typeMembers,
      ),
      (
        title: l10n.diveSites_edit_typeTags_tagsLabel,
        delta: req.tags,
        members: _tagMembers,
      ),
    ]);
    final count = req.siteIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.diveSites_bulkEdit_confirmTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.diveSites_bulkEdit_title(count)),
              const SizedBox(height: Spacing.s8),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.s4),
                  child: Text(line),
                ),
              if (sections.isNotEmpty)
                BulkChangeSummary(
                  sections: sections,
                  addingHeading: l10n.diveSites_bulkEdit_confirmAdding(count),
                  removingHeading: l10n.diveSites_bulkEdit_confirmRemoving(
                    count,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.diveSites_bulkEdit_confirmApply),
          ),
        ],
      ),
    );
    return ok ?? false;
  }
}
