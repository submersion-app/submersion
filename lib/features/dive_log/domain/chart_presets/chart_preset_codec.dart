import 'dart:convert';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';

/// The version this build writes into a preset's config.
const _configVersion = 1;

const _heliumCodes = {
  'with': HeliumCondition.withHelium,
  'without': HeliumCondition.withoutHelium,
};

const _decoCodes = {'deco': DecoCondition.deco, 'noDeco': DecoCondition.noDeco};

/// A stored preset config, read.
typedef DecodedChartPresetConfig = ({
  ChartPresetValues values,
  ChartPresetRule rule,
  Map<String, dynamic> raw,
});

/// Reads the `config` column of a `chart_presets` row.
///
/// It never throws. A switch the config does not hold reads as [builtIn]'s
/// value, so a metric added later needs no rewrite of stored presets, and
/// so does anything that cannot be read at all. A rule holding a key or a
/// value this build does not know is [ChartPresetRule.unreadable], and a
/// right axis metric it does not know is [ChartPresetValues.axisUnreadable]:
/// the chart draws with [builtIn]'s, and the stored one is kept. [raw] is
/// the config as stored, for [encodeChartPresetConfig] to write back on top
/// of.
DecodedChartPresetConfig decodeChartPresetConfig(
  String json, {
  required ChartPresetValues builtIn,
}) {
  final Object? parsed;
  try {
    parsed = jsonDecode(json);
  } on FormatException {
    return (values: builtIn, rule: ChartPresetRule.none, raw: const {});
  }
  if (parsed is! Map<String, dynamic>) {
    return (values: builtIn, rule: ChartPresetRule.none, raw: const {});
  }

  final stored = parsed['values'];
  final storedSwitches = stored is Map<String, dynamic>
      ? stored
      : const <String, dynamic>{};
  final axisName = parsed['rightAxisMetric'];
  final axis = ProfileRightAxisMetric.values
      .where((m) => m.name == axisName)
      .firstOrNull;
  final values = ChartPresetValues(
    switches: {
      for (final s in ChartPresetSwitch.values)
        s: switch (storedSwitches[s.storageKey]) {
          final bool on => on,
          _ => builtIn[s],
        },
    },
    rightAxisMetric: axis ?? builtIn.rightAxisMetric,
    // A name is stored and this build has no metric by it.
    axisUnreadable: axis == null && axisName is String,
  );
  return (values: values, rule: _decodeRule(parsed), raw: parsed);
}

ChartPresetRule _decodeRule(Map<String, dynamic> config) {
  if (!config.containsKey('rule')) return ChartPresetRule.none;
  const unreadable = ChartPresetRule(unreadable: true);
  final rule = config['rule'];
  if (rule is! Map<String, dynamic>) return unreadable;

  final modes = <DiveMode>{};
  var helium = HeliumCondition.any;
  var deco = DecoCondition.any;
  for (final entry in rule.entries) {
    switch (entry.key) {
      case 'modes':
        final names = entry.value;
        if (names is! List) return unreadable;
        for (final name in names) {
          final mode = DiveMode.values.where((m) => m.name == name);
          if (mode.isEmpty) return unreadable;
          modes.add(mode.first);
        }
      case 'helium':
        final condition = _heliumCodes[entry.value];
        if (condition == null) return unreadable;
        helium = condition;
      case 'deco':
        final condition = _decoCodes[entry.value];
        if (condition == null) return unreadable;
        deco = condition;
      default:
        return unreadable;
    }
  }
  return ChartPresetRule(modes: modes, helium: helium, deco: deco);
}

/// Writes [values] and [rule] as a preset's `config`, on top of [raw] (the
/// config as it was read), so the keys this build does not know are kept.
/// An unreadable [rule] is written back as it was stored, and so is a right
/// axis metric this build could not read: a write that changes a switch or
/// the rule must not replace it with the one this build drew in its place.
String encodeChartPresetConfig(
  ChartPresetValues values,
  ChartPresetRule rule, {
  Map<String, dynamic> raw = const {},
}) {
  final storedValues = raw['values'];
  final storedVersion = raw['v'];
  final storedAxis = raw['rightAxisMetric'];
  return jsonEncode({
    ...raw,
    // A newer build's version stands: this build only rewrote what it knows.
    'v': storedVersion is int && storedVersion > _configVersion
        ? storedVersion
        : _configVersion,
    'values': {
      if (storedValues is Map<String, dynamic>) ...storedValues,
      for (final s in ChartPresetSwitch.values) s.storageKey: values[s],
    },
    'rightAxisMetric': values.axisUnreadable && storedAxis is String
        ? storedAxis
        : values.rightAxisMetric.name,
    'rule': rule.unreadable && raw.containsKey('rule')
        ? raw['rule']
        : _encodeRule(rule),
  });
}

Map<String, dynamic> _encodeRule(ChartPresetRule rule) => {
  if (rule.modes.isNotEmpty)
    'modes': [
      for (final mode in DiveMode.values)
        if (rule.modes.contains(mode)) mode.name,
    ],
  for (final entry in _heliumCodes.entries)
    if (entry.value == rule.helium) 'helium': entry.key,
  for (final entry in _decoCodes.entries)
    if (entry.value == rule.deco) 'deco': entry.key,
};
