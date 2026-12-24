import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';

/// The id the Default preset goes by. Default is the diver's settings
/// columns read as a preset, so it has no row and this id is never stored.
const kDefaultChartPresetId = 'default';

/// The longest name a preset can have, in characters as a diver sees them
/// (an emoji or an accented letter is one), which is how the name fields
/// count their limit.
const kChartPresetNameMaxLength = 40;

/// [input] as a preset name: trimmed and cut to
/// [kChartPresetNameMaxLength] characters, never inside one, or null when
/// nothing is left.
String? validChartPresetName(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final characters = trimmed.characters;
  if (characters.length <= kChartPresetNameMaxLength) return trimmed;
  return characters.take(kChartPresetNameMaxLength).toString().trim();
}

/// What a chart preset holds: every [ChartPresetSwitch], on or off, and the
/// metric on the right axis.
@immutable
class ChartPresetValues {
  const ChartPresetValues({
    required this.switches,
    required this.rightAxisMetric,
    this.axisUnreadable = false,
  });

  /// Always holds every [ChartPresetSwitch].
  final Map<ChartPresetSwitch, bool> switches;
  final ProfileRightAxisMetric rightAxisMetric;

  /// The stored right axis metric is one this build does not know (a newer
  /// build wrote it). [rightAxisMetric] is then the built-in one, to draw
  /// with, and the stored one is kept as it was until the diver picks an
  /// axis this build can write.
  final bool axisUnreadable;

  bool operator [](ChartPresetSwitch s) => switches[s] ?? false;

  /// How many switches are on.
  int get shownCount => switches.values.where((on) => on).length;

  /// A copy with [switches] or [rightAxisMetric] replaced. Naming an axis
  /// is picking one, which ends [axisUnreadable].
  ChartPresetValues copyWith({
    Map<ChartPresetSwitch, bool>? switches,
    ProfileRightAxisMetric? rightAxisMetric,
  }) => ChartPresetValues(
    switches: switches ?? this.switches,
    rightAxisMetric: rightAxisMetric ?? this.rightAxisMetric,
    axisUnreadable: rightAxisMetric == null && axisUnreadable,
  );

  ChartPresetValues withSwitch(ChartPresetSwitch s, bool on) =>
      ChartPresetValues(
        switches: {...switches, s: on},
        rightAxisMetric: rightAxisMetric,
        axisUnreadable: axisUnreadable,
      );

  /// The diver picked [metric], which replaces an axis this build could
  /// not read, even when it is the metric that stood in for it.
  ChartPresetValues withRightAxisMetric(ProfileRightAxisMetric metric) =>
      ChartPresetValues(switches: switches, rightAxisMetric: metric);

  /// These values with the stored axis kept as it is, when [stored] holds
  /// one this build cannot read. For a write that carries the whole chart
  /// but in which the diver chose no axis.
  ChartPresetValues keepingUnreadableAxisOf(ChartPresetValues stored) =>
      stored.axisUnreadable
      ? ChartPresetValues(
          switches: switches,
          rightAxisMetric: stored.rightAxisMetric,
          axisUnreadable: true,
        )
      : this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChartPresetValues &&
          rightAxisMetric == other.rightAxisMetric &&
          axisUnreadable == other.axisUnreadable &&
          ChartPresetSwitch.values.every((s) => this[s] == other[s]);

  @override
  int get hashCode => Object.hash(
    rightAxisMetric,
    axisUnreadable,
    Object.hashAll([for (final s in ChartPresetSwitch.values) this[s]]),
  );
}

/// The helium condition of a [ChartPresetRule].
enum HeliumCondition { any, withHelium, withoutHelium }

/// The deco condition of a [ChartPresetRule].
enum DecoCondition { any, deco, noDeco }

/// When a preset is picked for a dive without the diver asking. Every
/// condition it sets must match; one with none set ([isEmpty]) never
/// matches, and the preset is only ever picked by hand.
@immutable
class ChartPresetRule {
  const ChartPresetRule({
    this.modes = const {},
    this.helium = HeliumCondition.any,
    this.deco = DecoCondition.any,
    this.unreadable = false,
  });

  /// No rule: picked by hand only.
  static const none = ChartPresetRule();

  /// The dive modes it matches. None picked means any mode.
  final Set<DiveMode> modes;
  final HeliumCondition helium;
  final DecoCondition deco;

  /// The stored rule holds a key or a value this build does not know (a
  /// newer build wrote it). It never matches here, and it is kept as it was
  /// stored until the diver sets a rule this build can write.
  final bool unreadable;

  bool get isEmpty =>
      !unreadable &&
      modes.isEmpty &&
      helium == HeliumCondition.any &&
      deco == DecoCondition.any;

  ChartPresetRule copyWith({
    Set<DiveMode>? modes,
    HeliumCondition? helium,
    DecoCondition? deco,
  }) => ChartPresetRule(
    modes: modes ?? this.modes,
    helium: helium ?? this.helium,
    deco: deco ?? this.deco,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChartPresetRule &&
          setEquals(modes, other.modes) &&
          helium == other.helium &&
          deco == other.deco &&
          unreadable == other.unreadable;

  @override
  int get hashCode =>
      Object.hash(Object.hashAllUnordered(modes), helium, deco, unreadable);
}

/// A named set of chart switches a diver can load on the dive profile chart
/// (issue #5504), with the rule that picks it for a dive.
@immutable
class ChartPreset {
  const ChartPreset({
    required this.id,
    required this.diverId,
    required this.name,
    required this.values,
    required this.rule,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
    this.rawConfig = const {},
  });

  final String id;
  final String diverId;
  final String name;
  final ChartPresetValues values;
  final ChartPresetRule rule;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The config as stored, so a rewrite keeps the keys this build does not
  /// know.
  final Map<String, dynamic> rawConfig;

  bool get isDefault => id == kDefaultChartPresetId;

  ChartPreset copyWith({
    String? name,
    ChartPresetValues? values,
    ChartPresetRule? rule,
    int? sortOrder,
    DateTime? updatedAt,
    Map<String, dynamic>? rawConfig,
  }) => ChartPreset(
    id: id,
    diverId: diverId,
    name: name ?? this.name,
    values: values ?? this.values,
    rule: rule ?? this.rule,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    rawConfig: rawConfig ?? this.rawConfig,
  );
}
