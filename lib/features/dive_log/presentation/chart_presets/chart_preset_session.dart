import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_state.dart';

/// What the chart state remembers about presets from one dive to the next
/// (issue #5504). Plain bookkeeping: the notifier that owns it makes every
/// decision and every state write.
class ChartPresetSession {
  /// The chart surfaces on screen and the dive each shows, in the order they
  /// announced it. The last one is the surface on top.
  final gates = <Object, ChartPresetDiveFacts>{};

  /// The dive most recently put on screen, as it was when it was resolved.
  /// Null when no surface shows one.
  ChartPresetDiveFacts? shown;

  /// The preset the last settled dive called for. A preset loads only when
  /// a dive calls for a different one, which is what lets toggles, and a
  /// preset picked by hand, carry over between dives that agree.
  String calledFor = kDefaultChartPresetId;

  /// The preset in effect and its values as last read from storage, to tell
  /// a change to them from a change to some other preset.
  String inEffectId = kDefaultChartPresetId;
  ChartPresetValues? inEffectStored;

  /// The dive whose preset is being waited for, and whether the wait is on
  /// its deco verdict (otherwise on the preset list alone).
  ChartPresetDiveFacts? pending;
  bool pendingOnVerdict = false;

  /// The chart state under the pending mask.
  ProfileLegendState? held;

  /// Tells the notifier when the awaited verdict lands.
  ProviderSubscription<Object?>? verdictSubscription;

  /// The list's ids and rules in order, as last seen.
  String? rulesSignature;

  bool hasGateOn(String diveId) =>
      gates.values.any((facts) => facts.diveId == diveId);

  /// The dive of the surface on top, if any surface is on screen.
  ChartPresetDiveFacts? get onTop => gates.isEmpty ? null : gates.values.last;
}

/// [named]'s ids and rules in list order. It changes when a preset is
/// added, removed or moved, or a rule is edited: everything that can change
/// which preset a dive calls for, and nothing else.
String chartPresetRulesSignature(List<ChartPreset> named) => [
  for (final preset in named)
    [
      preset.id,
      (preset.rule.modes.map((mode) => mode.name).toList()..sort()).join(','),
      preset.rule.helium.name,
      preset.rule.deco.name,
      preset.rule.unreadable,
    ].join(':'),
].join('|');

/// The stored values of [presetId]: [defaults] for Default, a named
/// preset's own, or null when [named] holds no such preset.
ChartPresetValues? storedChartPresetValues(
  String presetId,
  List<ChartPreset> named,
  ChartPresetValues defaults,
) {
  if (presetId == kDefaultChartPresetId) return defaults;
  for (final preset in named) {
    if (preset.id == presetId) return preset.values;
  }
  return null;
}

/// A dive's deco verdict as the resolver reads it. A verdict that failed
/// to load is none at all: the wait ends and a deco rule does not match.
DecoVerdict decoVerdictOf(AsyncValue<bool?> verdict) {
  if (verdict.hasError) return DecoVerdict.none;
  if (!verdict.hasValue) return DecoVerdict.loading;
  return switch (verdict.value) {
    true => DecoVerdict.deco,
    false => DecoVerdict.noDeco,
    null => DecoVerdict.none,
  };
}
