import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/rig_composer.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// The planned dive of the shared rig (issue #5249): its depth and bottom
/// time as two short typed fields, in place of two full-width sliders.
///
/// A value in range is sent to [planRigNotifierProvider] as it is typed. One
/// that cannot be read or is out of range marks its field and is not sent;
/// the rig's own value returns when the field is left.
class PlanRigProfileFields extends ConsumerStatefulWidget {
  const PlanRigProfileFields({super.key});

  static const depthKey = ValueKey('plan-rig-depth');
  static const bottomKey = ValueKey('plan-rig-bottom');

  /// The bounds the sliders had.
  static const double minDepthM = 5;
  static const double maxDepthM = 60;
  static const int minMinutes = 5;
  static const int maxMinutes = 90;

  @override
  ConsumerState<PlanRigProfileFields> createState() =>
      _PlanRigProfileFieldsState();
}

class _PlanRigProfileFieldsState extends ConsumerState<PlanRigProfileFields> {
  final _depth = TextEditingController();
  final _bottom = TextEditingController();
  final _depthFocus = FocusNode();
  final _bottomFocus = FocusNode();
  bool _depthBad = false;
  bool _bottomBad = false;

  @override
  void initState() {
    super.initState();
    _depthFocus.addListener(_onDepthFocus);
    _bottomFocus.addListener(_onBottomFocus);
  }

  @override
  void dispose() {
    _depthFocus
      ..removeListener(_onDepthFocus)
      ..dispose();
    _bottomFocus
      ..removeListener(_onBottomFocus)
      ..dispose();
    _depth.dispose();
    _bottom.dispose();
    super.dispose();
  }

  /// A field left with text that was never sent goes back to the rig's.
  void _onDepthFocus() {
    if (!mounted || _depthFocus.hasFocus) return;
    final rig = ref.read(planRigNotifierProvider);
    setState(() {
      _depth.text = _depthText(ref.read(unitFormatterProvider), rig.maxDepthM);
      _depthBad = false;
    });
  }

  void _onBottomFocus() {
    if (!mounted || _bottomFocus.hasFocus) return;
    setState(() {
      _bottom.text = '${ref.read(planRigNotifierProvider).bottomMinutes}';
      _bottomBad = false;
    });
  }

  static String _depthText(UnitFormatter units, double metres) =>
      formatRoundedForInput(units.convertDepth(metres), 0);

  /// The depth [text] means, in metres, when it is in range.
  static double? _depthOf(UnitFormatter units, String text) {
    final read = readNumber(text);
    if (read is! NumberValue) return null;
    final metres = units.depthToMeters(read.value);
    // Half a foot of slack, so a bound typed as shown in feet is accepted.
    const slack = 0.16;
    return metres >= PlanRigProfileFields.minDepthM - slack &&
            metres <= PlanRigProfileFields.maxDepthM + slack
        ? metres.clamp(
            PlanRigProfileFields.minDepthM,
            PlanRigProfileFields.maxDepthM,
          )
        : null;
  }

  static int? _minutesOf(String text) {
    final read = readNumber(text, integer: true);
    if (read is! NumberValue) return null;
    final minutes = read.value.round();
    return minutes >= PlanRigProfileFields.minMinutes &&
            minutes <= PlanRigProfileFields.maxMinutes
        ? minutes
        : null;
  }

  /// Shows [text] in [controller] unless what is typed already means it.
  static void _show(TextEditingController controller, String text, bool same) {
    if (!same && controller.text != text) controller.text = text;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final rig = ref.watch(planRigNotifierProvider);
    final notifier = ref.read(planRigNotifierProvider.notifier);

    // A rig changed on the other page, or by a seed, shows here; text the
    // diver is typing that already means the rig's value is left alone, and
    // so is text that is marked: it was never sent.
    final typedDepth = _depthOf(units, _depth.text);
    _show(
      _depth,
      _depthText(units, rig.maxDepthM),
      _depthBad ||
          (typedDepth != null &&
              _depthText(units, typedDepth) ==
                  _depthText(units, rig.maxDepthM)),
    );
    _show(
      _bottom,
      '${rig.bottomMinutes}',
      _bottomBad || _minutesOf(_bottom.text) == rig.bottomMinutes,
    );

    InputDecoration decoration(String label, String unit, bool bad) =>
        InputDecoration(
          labelText: label,
          suffixText: unit,
          isDense: true,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          error: bad ? const SizedBox.shrink() : null,
        );

    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s12),
      child: Wrap(
        spacing: Spacing.s12,
        runSpacing: Spacing.s12,
        children: [
          SizedBox(
            width: RigComposer.bodyFieldWidth,
            child: NumberField(
              key: PlanRigProfileFields.depthKey,
              controller: _depth,
              focusNode: _depthFocus,
              validates: false,
              decoration: decoration(
                l10n.diveLog_detail_stat_maxDepth,
                units.depthSymbol,
                _depthBad,
              ),
              onChanged: (_) {
                final metres = _depthOf(units, _depth.text);
                setState(() => _depthBad = metres == null);
                if (metres != null) notifier.setMaxDepth(metres);
              },
            ),
          ),
          SizedBox(
            width: RigComposer.bodyFieldWidth,
            child: NumberField(
              key: PlanRigProfileFields.bottomKey,
              controller: _bottom,
              focusNode: _bottomFocus,
              integer: true,
              validates: false,
              decoration: decoration(
                l10n.diveLog_detail_stat_bottomTime,
                l10n.divePlanner_label_minutesUnit,
                _bottomBad,
              ),
              onChanged: (_) {
                final minutes = _minutesOf(_bottom.text);
                setState(() => _bottomBad = minutes == null);
                if (minutes != null) notifier.setBottomMinutes(minutes);
              },
            ),
          ),
        ],
      ),
    );
  }
}
