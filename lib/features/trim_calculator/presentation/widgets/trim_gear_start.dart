import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/buoyancy_physics.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/providers/plan_trim_source_provider.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_view.dart';
import 'package:submersion/features/weight_planner/presentation/helpers/plan_rig_body.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_editor.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Trim Calculator's From your gear (issue #5028): the rig shared with
/// the Weight Calculator, edited here, and the trim of a planned dive on it,
/// checked at the safety stop with cylinders at the default reserve.
class TrimGearStart extends ConsumerStatefulWidget {
  const TrimGearStart({super.key});

  static const resetKey = ValueKey('trim-calculator-reset');

  @override
  ConsumerState<TrimGearStart> createState() => _TrimGearStartState();
}

class _TrimGearStartState extends ConsumerState<TrimGearStart> {
  TrimTryoutController? _controller;
  PlanTrimSource? _source;
  List<String> _setIds = const [];
  ({double? height, double? mass, DiverSex? sex})? _body;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// The try-out for [source]. A change to the rig's equipment sets (one
  /// added, removed or swapped) starts the lead over from their presets; any
  /// other change to the rig (a cylinder, the water, the body, depth and
  /// time) keeps the diver's edits.
  TrimTryoutController _controllerFor(
    PlanTrimSource source,
    List<String> setIds,
    ({double? height, double? mass, DiverSex? sex}) body,
  ) {
    final c = _controller;
    if (c != null && listEquals(setIds, _setIds)) {
      if (!identical(source, _source) || body != _body) {
        c.rebase(
          _sceneAt(source, body),
          modelLeadKg: source.seedLeadKg,
          seedLeadRows: source.seedRows,
        );
      }
    } else {
      // The old controller may still be listened to by the frame being
      // built over; let it go once that frame is done.
      if (c != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
      }
      _controller = TrimTryoutController(
        sceneAt: _sceneAt(source, body),
        openingTimestamp: null,
        seedLeadRows: source.seedRows,
        modelLeadKg: source.seedLeadKg,
      );
    }
    _source = source;
    _setIds = setIds;
    _body = body;
    return _controller!;
  }

  static TrimSceneAt _sceneAt(
    PlanTrimSource source,
    ({double? height, double? mass, DiverSex? sex}) body,
  ) => TrimSceneBase(
    dive: source.dive,
    outcome: source.outcome,
    heightCm: body.height,
    bodyMassKg: body.mass,
    sex: body.sex,
  ).at;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final rig = ref.watch(planRigNotifierProvider);
    final typed = planRigBody(rig, units);
    final body = (
      height: typed.heightCm ?? ref.watch(latestDiverHeightProvider).value,
      mass:
          typed.weightKg ??
          ref.watch(latestDiverWeightProvider).value?.weightKg,
      sex: ref.watch(diverBodyProfileProvider).value?.sex,
    );
    final sourceAsync = ref.watch(planTrimSourceProvider);
    // AsyncValue.value keeps the last source while the rig is re-weighed, so
    // the figure stays on screen behind a change.
    final source = rig.tanks.isEmpty ? null : sourceAsync.value;
    final controller = source == null
        ? null
        : _controllerFor(source, source.setIds, body);

    final Widget figure;
    if (source != null && controller != null) {
      figure = TrimTryoutView(
        controller: controller,
        caption: l10n.trim_card_caption,
        moments: [
          for (final s in source.outcome.result.samples)
            TrimMoment(timestamp: s.timestamp, depthM: s.depthM),
        ],
        units: units,
        suggestedLeadKg: source.suggestedKg,
      );
    } else if (rig.tanks.isNotEmpty && sourceAsync.isLoading) {
      figure = const Padding(
        padding: EdgeInsets.all(Spacing.s32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (sourceAsync.hasError) {
      figure = Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Text(l10n.common_error_tryAgain),
      );
    } else {
      figure = Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Text(l10n.trim_rig_needCylinder, textAlign: TextAlign.center),
      );
    }

    return TrimStartScroll(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: TrimSectionCard(
            icon: Icons.backpack_outlined,
            title: l10n.trim_rig_title,
            help: [
              l10n.trim_rig_checkedAt(
                units.formatPressure(BuoyancyPhysics.defaultReserveBar),
              ),
            ],
            trailing: controller == null
                ? null
                : OutlinedButton.icon(
                    key: TrimGearStart.resetKey,
                    onPressed: controller.reset,
                    icon: const Icon(Icons.restart_alt),
                    label: Text(l10n.trim_tryout_reset),
                  ),
            child: const PlanRigEditor(showProfile: true),
          ),
        ),
        const SizedBox(height: Spacing.s12),
        figure,
      ],
    );
  }
}
