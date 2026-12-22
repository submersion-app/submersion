part of 'site_bulk_edit_page.dart';

/// The page's gated rows: the location text fields, water type and
/// difficulty, and the entry and exit methods.
extension _SiteBulkEditRows on _SiteBulkEditPageState {
  String _label(_Field f) {
    final l10n = context.l10n;
    return switch (f) {
      _Field.country => l10n.diveSites_edit_field_country_label,
      _Field.region => l10n.diveSites_edit_field_region_label,
      _Field.city => l10n.diveSites_edit_field_city_label,
      _Field.island => l10n.diveSites_edit_field_island_label,
      _Field.bodyOfWater => l10n.diveSites_edit_field_bodyOfWater_label,
      _Field.waterType => l10n.diveSites_edit_section_waterType,
      _Field.difficulty => l10n.diveSites_edit_section_difficultyLevel,
      _Field.entry => l10n.diveSites_edit_access_entryMethod_label,
      _Field.exit => l10n.diveSites_edit_access_exitMethod_label,
    };
  }

  Widget _gate(_Field f, Widget child) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
    child: BulkFieldGate(
      key: ValueKey('siteBulk_gate_${f.name}'),
      enabled: _enabled.contains(f),
      onChanged: (on) => _toggle(f, on),
      child: child,
    ),
  );

  /// A text field; switched on and left blank, it clears the field.
  Widget _textRow(_Field f) => _gate(
    f,
    TextField(
      key: ValueKey('siteBulk_field_${f.name}'),
      controller: _text[f],
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(labelText: _label(f)),
    ),
  );

  Widget _waterTypeRow() => _gate(
    _Field.waterType,
    _choice<WaterType>(
      _Field.waterType,
      WaterType.values,
      _waterType,
      (v) => v.localizedName(context.l10n),
      (v) => _update(() => _waterType = v),
    ),
  );

  Widget _difficultyRow() => _gate(
    _Field.difficulty,
    _choice<SiteDifficulty>(
      _Field.difficulty,
      SiteDifficulty.values,
      _difficulty,
      (v) => v.localizedName(context.l10n),
      (v) => _update(() => _difficulty = v),
    ),
  );

  /// One of [values] or None, which clears the field.
  Widget _choice<T extends Enum>(
    _Field f,
    List<T> values,
    T? current,
    String Function(T) name,
    ValueChanged<T?> onChanged,
  ) => DropdownButtonFormField<T?>(
    key: ValueKey('siteBulk_field_${f.name}'),
    initialValue: current,
    isExpanded: true,
    decoration: InputDecoration(labelText: _label(f)),
    items: [
      DropdownMenuItem<T?>(child: Text(context.l10n.diveSites_bulkEdit_none)),
      for (final v in values)
        DropdownMenuItem<T?>(value: v, child: Text(name(v))),
    ],
    onChanged: onChanged,
  );

  /// Add, remove or replace, then the methods to apply that way.
  Widget _methodsRow(_Field f) {
    final l10n = context.l10n;
    final entry = f == _Field.entry;
    final mode = entry ? _entryMode : _exitMode;
    final picked = entry ? _entryPicked : _exitPicked;
    return _gate(
      f,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_label(f), style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: Spacing.s8),
          SegmentedButton<SiteMethodsMode>(
            key: ValueKey('siteBulk_mode_${f.name}'),
            showSelectedIcon: false,
            segments: [
              for (final m in SiteMethodsMode.values)
                ButtonSegment(value: m, label: Text(_modeLabel(m))),
            ],
            selected: {mode},
            onSelectionChanged: (s) => _update(() {
              if (entry) {
                _entryMode = s.single;
              } else {
                _exitMode = s.single;
              }
            }),
          ),
          const SizedBox(height: Spacing.s8),
          Wrap(
            spacing: Spacing.s8,
            runSpacing: Spacing.s8,
            children: [
              for (final m in EntryMethod.values)
                FilterChip(
                  label: Text(m.localizedName(l10n)),
                  selected: picked.contains(m),
                  // Read afresh, not the set this build captured: a second
                  // tap before the next frame must not drop the first.
                  onSelected: (on) => _update(() {
                    final next = {...entry ? _entryPicked : _exitPicked};
                    on ? next.add(m) : next.remove(m);
                    if (entry) {
                      _entryPicked = next;
                    } else {
                      _exitPicked = next;
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _modeLabel(SiteMethodsMode m) => switch (m) {
    SiteMethodsMode.add => context.l10n.diveLog_bulkEdit_modeAdd,
    SiteMethodsMode.remove => context.l10n.diveLog_bulkEdit_modeRemove,
    SiteMethodsMode.replace => context.l10n.diveLog_bulkEdit_modeReplace,
  };
}
