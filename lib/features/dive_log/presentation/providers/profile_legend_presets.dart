part of 'profile_legend_provider.dart';

/// How the chart state loads chart presets (issue #5504): which dive is on
/// screen, which preset it calls for, and the wait for a deco verdict.
///
/// The rules, as the design states them:
///
/// * A preset loads only when the dive shown calls for a different preset
///   than the previous dive did. Otherwise nothing is touched, so toggles
///   carry over as they always have, and so does a preset picked by hand.
/// * A dive is resolved when it is put on screen, and not again while it
///   stays there.
/// * While the answer hinges on a deco verdict that is still loading, the
///   switches a preset holds are all off (the chart draws depth alone) and
///   the real ones are held aside.
mixin _ProfileLegendPresets on _$ProfileLegend {
  final _presets = ChartPresetSession();

  /// The named presets, an empty list when they failed to load, or null
  /// while they are still loading for the first time.
  List<ChartPreset>? get _loadedPresets {
    final named = ref.read(chartPresetsProvider);
    if (named.hasValue) return named.value;
    return named.hasError ? const [] : null;
  }

  ChartPresetValues get _defaultPresetValues =>
      ref.read(defaultChartPresetValuesProvider);

  bool _presetExists(String presetId, List<ChartPreset> named) =>
      presetId == kDefaultChartPresetId ||
      named.any((preset) => preset.id == presetId);

  /// [base] with the stored values of the preset in effect, which is what a
  /// freshly built or reset chart state starts from. A wait in progress
  /// carries on, with the result held and its masked form returned, unless
  /// its answer is already in.
  ProfileLegendState _seededWithPresetInEffect(ProfileLegendState base) {
    final named = _loadedPresets;
    // A rebuild closed every subscription the last build made.
    _presets.verdictSubscription = null;
    _presets.rulesSignature ??= named == null
        ? null
        : chartPresetRulesSignature(named);
    final seeded = _loaded(
      base,
      named != null && _presetExists(_presets.inEffectId, named)
          ? _presets.inEffectId
          : kDefaultChartPresetId,
      named ?? const [],
    );
    final pending = _presets.pending;
    if (pending == null) return seeded;
    // A notifier due a rebuild has its listeners paused until it runs, so a
    // verdict or a preset list that landed in between told nobody. The dive
    // is resolved again here: listening afresh alone would wait for a change
    // that already happened.
    final resolution = _resolution(pending, named);
    if (resolution is ChartPresetResolved && named != null) {
      _closeVerdictSubscription();
      _presets
        ..pending = null
        ..held = null;
      final changed = resolution.presetId != _presets.calledFor;
      _presets.calledFor = resolution.presetId;
      return changed ? _loaded(base, resolution.presetId, named) : seeded;
    }
    _presets.held = seeded;
    return legendMaskedForPending(seeded);
  }

  /// Follows the stored presets, for [build] to call.
  void _listenToStoredPresets() {
    ref.listen(
      defaultChartPresetValuesProvider,
      (_, _) => _storedPresetsChanged(),
    );
    ref.listen(chartPresetsProvider, (_, _) => _storedPresetsChanged());
  }

  /// A chart surface (the dive page, the fullscreen profile, the dive list's
  /// profile panel) is showing [facts]'s dive. [gate] identifies the
  /// surface. A no-op when that dive is the one already shown.
  void announceDive(Object gate, ChartPresetDiveFacts facts) {
    _presets.gates
      ..remove(gate)
      ..[gate] = facts;
    _showDive(facts);
  }

  /// The surface [gate] is gone. When no surface is left on the dive shown,
  /// the dive of the surface now on top is shown again, and with none left
  /// any wait ends.
  void releaseGate(Object gate) {
    if (_presets.gates.remove(gate) == null) return;
    // Called from a widget's dispose, which must not write a provider.
    Future.microtask(() {
      if (!ref.mounted) return;
      final shown = _presets.shown;
      if (shown == null || _presets.hasGateOn(shown.diveId)) return;
      _presets.shown = null;
      final beneath = _presets.onTop;
      if (beneath == null) {
        state = _withoutPending();
      } else {
        _showDive(beneath);
      }
    });
  }

  /// Whether announcing [facts] now would change what the chart draws:
  /// load another preset, start a wait or end one. Reads only, so a surface
  /// can ask while it builds and keep its chart off screen for the one frame
  /// before the change lands.
  bool wouldChangeFor(ChartPresetDiveFacts facts) {
    if (_presets.shown?.diveId == facts.diveId) return false;
    final named = _loadedPresets;
    if (named == null) return true;
    return switch (resolveChartPreset(named, facts, DecoVerdict.loading)) {
      ChartPresetPending() => true,
      ChartPresetResolved(:final presetId) =>
        presetId != _presets.calledFor || state.presetPending,
    };
  }

  /// The diver picked [presetId] in the chart options. Loads its stored
  /// values now and ends any wait. It does not change what the dive on
  /// screen called for, so the pick carries over like any toggle until a
  /// dive calls for a different preset.
  void loadPreset(String presetId) {
    final named = _loadedPresets ?? const <ChartPreset>[];
    state = _loaded(
      _withoutPending(),
      _presetExists(presetId, named) ? presetId : kDefaultChartPresetId,
      named,
    );
  }

  /// The chart was just saved as [presetId] ("Save current view"), which is
  /// now the preset in effect. Nothing else moves: the chart already shows
  /// what was stored.
  void markSavedAs(String presetId) {
    _presets
      ..inEffectId = presetId
      ..inEffectStored = storedChartPresetValues(
        presetId,
        _loadedPresets ?? const [],
        _defaultPresetValues,
      );
    state = state.copyWith(presetId: presetId);
  }

  void _showDive(ChartPresetDiveFacts facts) {
    if (_presets.shown?.diveId == facts.diveId) return;
    _presets.shown = facts;
    _apply(facts, _withoutPending());
  }

  /// Writes [base] as the dive [facts] calls for: with its preset loaded
  /// when that differs from what the previous dive called for, or masked
  /// when the answer is not known yet. True when a preset was loaded.
  bool _apply(ChartPresetDiveFacts facts, ProfileLegendState base) {
    final named = _loadedPresets;
    final resolution = _resolution(facts, named);
    if (resolution is! ChartPresetResolved || named == null) {
      _presets
        ..pending = facts
        ..held = base;
      state = legendMaskedForPending(base);
      return false;
    }
    _closeVerdictSubscription();
    final changed = resolution.presetId != _presets.calledFor;
    _presets.calledFor = resolution.presetId;
    if (changed || !_presetExists(base.presetId, named)) {
      state = _loaded(base, resolution.presetId, named);
      return true;
    }
    state = base;
    return false;
  }

  /// The preset [facts]'s dive calls for. The deco verdict is read, and
  /// listened for, only when the list reaches a rule that needs it.
  ChartPresetResolution _resolution(
    ChartPresetDiveFacts facts,
    List<ChartPreset>? named,
  ) {
    if (named == null) return const ChartPresetPending();
    final withoutVerdict = resolveChartPreset(
      named,
      facts,
      DecoVerdict.loading,
    );
    if (withoutVerdict is! ChartPresetPending) return withoutVerdict;
    _presets.pendingOnVerdict = true;
    if (_presets.verdictSubscription == null) _listenForVerdict(facts);
    return resolveChartPreset(
      named,
      facts,
      decoVerdictOf(ref.read(diveDecoVerdictProvider(facts.diveId))),
    );
  }

  void _listenForVerdict(ChartPresetDiveFacts facts) {
    _presets.verdictSubscription = ref.listen(
      diveDecoVerdictProvider(facts.diveId),
      (_, _) => _pendingMoved(),
    );
  }

  void _closeVerdictSubscription() {
    _presets.verdictSubscription?.close();
    _presets
      ..verdictSubscription = null
      ..pendingOnVerdict = false;
  }

  /// Something the wait hinges on changed: the verdict, or the list.
  void _pendingMoved() {
    final facts = _presets.pending;
    if (facts == null) return;
    final named = _loadedPresets;
    if (_resolution(facts, named) is! ChartPresetResolved) return;
    // A preset loaded here takes its stored values as they are now. One
    // left in place got the held switches back, and its stored values may
    // have changed while the chart waited.
    if (!_apply(facts, _withoutPending()) && named != null) {
      _followStoredValues(named);
    }
  }

  /// Ends any wait and returns the chart state with the held switches put
  /// back. Whatever else changed during the wait (a source, the zoom mode)
  /// is kept.
  ProfileLegendState _withoutPending() {
    _closeVerdictSubscription();
    final held = _presets.held;
    _presets
      ..pending = null
      ..held = null;
    return held == null ? state : legendWithSwitchesOf(state, held);
  }

  /// [base] with [presetId] loaded from storage, noted as the preset in
  /// effect. An id [named] does not hold loads Default.
  ProfileLegendState _loaded(
    ProfileLegendState base,
    String presetId,
    List<ChartPreset> named,
  ) {
    final defaults = _defaultPresetValues;
    final stored = storedChartPresetValues(presetId, named, defaults);
    final id = stored == null ? kDefaultChartPresetId : presetId;
    final values = stored ?? defaults;
    _presets
      ..inEffectId = id
      ..inEffectStored = values;
    return legendWithChartPreset(base, id, values);
  }

  /// The Default preset or the list of named ones changed: an edit in
  /// Settings, a sync, another diver becoming active, or a save from this
  /// chart.
  void _storedPresetsChanged() {
    final named = _loadedPresets;
    // Noted before anything else, a wait included: a list change that
    // arrives during one must not read as a rule change the next time.
    var rulesChanged = false;
    if (named != null) {
      final signature = chartPresetRulesSignature(named);
      rulesChanged = signature != _presets.rulesSignature;
      _presets.rulesSignature = signature;
    }
    if (_presets.pending != null) {
      _pendingMoved();
      return;
    }
    if (named == null) return;

    final inEffectGone = !_presetExists(state.presetId, named);
    if (rulesChanged || inEffectGone) {
      // The rules, the order or the preset in effect itself moved: the dive
      // on screen is resolved again.
      final shown = _presets.shown;
      if (shown != null && _presets.hasGateOn(shown.diveId)) {
        if (_apply(shown, state) || _presets.pending != null) return;
      } else if (inEffectGone) {
        state = _loaded(state, kDefaultChartPresetId, named);
        return;
      }
    }

    _followStoredValues(named);
  }

  /// Follows the stored values of the preset in effect: a change to them
  /// resets the chart to them, as a change to a default always has. A
  /// change that only brings them to what the chart already shows is this
  /// chart's own save, which must reset nothing.
  void _followStoredValues(List<ChartPreset> named) {
    final stored = storedChartPresetValues(
      state.presetId,
      named,
      _defaultPresetValues,
    );
    if (stored == null || stored == _presets.inEffectStored) return;
    _presets.inEffectStored = stored;
    if (!legendDiffersFromPreset(state, stored)) return;
    ref.invalidateSelf();
  }
}
