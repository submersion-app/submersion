import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Whether a dive owed decompression, as far as it is known yet.
enum DecoVerdict {
  /// Still being worked out.
  loading,
  deco,
  noDeco,

  /// The dive has none: no profile, or an analysis that failed. It matches
  /// a rule only when the rule sets no deco condition.
  none,
}

/// What a preset rule reads of a dive.
@immutable
class ChartPresetDiveFacts {
  const ChartPresetDiveFacts({
    required this.diveId,
    required this.mode,
    required this.hasHelium,
  });

  /// [dive] must carry its tanks: a dive loaded for a list has none, and
  /// would read as a dive without helium.
  factory ChartPresetDiveFacts.of(Dive dive) => ChartPresetDiveFacts(
    diveId: dive.id,
    mode: dive.diveMode,
    hasHelium: dive.tanks.any((tank) => tank.gasMix.he > 0),
  );

  final String diveId;
  final DiveMode mode;

  /// At least one tank on the dive holds helium. A dive with no tanks has
  /// none.
  final bool hasHelium;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChartPresetDiveFacts &&
          diveId == other.diveId &&
          mode == other.mode &&
          hasHelium == other.hasHelium;

  @override
  int get hashCode => Object.hash(diveId, mode, hasHelium);
}

/// Which preset a dive calls for.
sealed class ChartPresetResolution {
  const ChartPresetResolution();
}

/// The dive calls for [presetId]: a named preset's id, or
/// [kDefaultChartPresetId] when no rule matches.
class ChartPresetResolved extends ChartPresetResolution {
  const ChartPresetResolved(this.presetId);

  final String presetId;
}

/// The answer hinges on a deco verdict that is still loading.
class ChartPresetPending extends ChartPresetResolution {
  const ChartPresetPending();
}

/// The preset [facts]' dive calls for: the first of [named], in list order,
/// whose rule matches, else Default.
///
/// The list is walked in order, so a rule that matches without a deco
/// condition wins over a later one that needs the verdict, and the result
/// is [ChartPresetPending] only when a rule reached has its mode and helium
/// conditions met, sets a deco condition, and [verdict] is
/// [DecoVerdict.loading]. A caller that has not read the verdict yet passes
/// [DecoVerdict.loading] and reads it only when told to wait.
ChartPresetResolution resolveChartPreset(
  List<ChartPreset> named,
  ChartPresetDiveFacts facts,
  DecoVerdict verdict,
) {
  for (final preset in named) {
    final rule = preset.rule;
    if (rule.isEmpty || rule.unreadable) continue;
    if (rule.modes.isNotEmpty && !rule.modes.contains(facts.mode)) continue;
    final heliumMatches = switch (rule.helium) {
      HeliumCondition.any => true,
      HeliumCondition.withHelium => facts.hasHelium,
      HeliumCondition.withoutHelium => !facts.hasHelium,
    };
    if (!heliumMatches) continue;
    if (rule.deco == DecoCondition.any) return ChartPresetResolved(preset.id);
    switch (verdict) {
      case DecoVerdict.loading:
        return const ChartPresetPending();
      case DecoVerdict.deco:
        if (rule.deco == DecoCondition.deco) {
          return ChartPresetResolved(preset.id);
        }
      case DecoVerdict.noDeco:
        if (rule.deco == DecoCondition.noDeco) {
          return ChartPresetResolved(preset.id);
        }
      case DecoVerdict.none:
        break;
    }
  }
  return const ChartPresetResolved(kDefaultChartPresetId);
}
