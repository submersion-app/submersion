import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/dive_log/presentation/providers/buoyancy_twin_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/providers/trim_calculator_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_dive_picker.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_workbench.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Trim Calculator's From a dive (issue #5028): a logged dive's rig,
/// [diveId] when the dive page's Check trim opens it, else the diver's
/// latest dive; Change dive picks another. Nothing here is saved.
class TrimDiveStart extends ConsumerStatefulWidget {
  const TrimDiveStart({super.key, required this.startSwitch, this.diveId});

  final String? diveId;

  /// The page's From your gear | From a dive control, shown in the bar.
  final Widget startSwitch;

  static const changeDiveKey = ValueKey('trim-calculator-change-dive');
  static const resetKey = TrimWorkbench.resetKey;

  @override
  ConsumerState<TrimDiveStart> createState() => _TrimDiveStartState();
}

class _TrimDiveStartState extends ConsumerState<TrimDiveStart> {
  /// The dive picked with Change dive, which outranks the one opened on
  /// until another is handed in.
  String? _picked;

  @override
  void didUpdateWidget(TrimDiveStart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.diveId != widget.diveId) _picked = null;
  }

  Future<void> _changeDive() async {
    final id = await showTrimDivePicker(context);
    if (id != null && mounted) setState(() => _picked = id);
  }

  @override
  Widget build(BuildContext context) {
    final id = _picked ?? widget.diveId;
    Widget trim(String diveId) => _DiveTrim(
      key: ValueKey(diveId),
      diveId: diveId,
      startSwitch: widget.startSwitch,
      onChangeDive: _changeDive,
    );
    // With no dive to show, the bar and its switch still do.
    Widget waiting(Widget child) => TrimWorkbench(
      startSwitch: widget.startSwitch,
      units: ref.watch(unitFormatterProvider),
      placeholder: child,
    );
    if (id != null) return trim(id);
    return ref
        .watch(trimCalculatorLatestDiveIdProvider)
        .when(
          data: (latest) => latest == null
              ? waiting(_Message(text: context.l10n.trim_calculator_noDives))
              : trim(latest),
          loading: () => waiting(const CircularProgressIndicator()),
          error: (_, _) =>
              waiting(_Message(text: context.l10n.common_error_tryAgain)),
        );
  }
}

/// One dive in the calculator: its name and Change dive, then the figure
/// and its controls once the buoyancy model has an outcome.
class _DiveTrim extends ConsumerStatefulWidget {
  const _DiveTrim({
    super.key,
    required this.diveId,
    required this.startSwitch,
    required this.onChangeDive,
  });

  final String diveId;
  final Widget startSwitch;
  final VoidCallback onChangeDive;

  @override
  ConsumerState<_DiveTrim> createState() => _DiveTrimState();
}

class _DiveTrimState extends ConsumerState<_DiveTrim> {
  TrimSceneBase? _base;
  TrimTryoutController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// The controller for this dive, outcome and body. The dive's own saved
  /// edit or a new body starts the try-out over on the new rig; the same
  /// dive read again (another dive saved, a sync applied) or the model
  /// refitted keeps the diver's changes.
  TrimTryoutController _controllerFor(
    Dive dive,
    BuoyancyTwinOutcome outcome,
    ({double? height, double? mass, DiverSex? sex}) body,
  ) {
    final b = _base;
    final c = _controller;
    final sameRig =
        b != null &&
        c != null &&
        b.dive == dive &&
        b.heightCm == body.height &&
        b.bodyMassKg == body.mass &&
        b.sex == body.sex;
    if (sameRig && identical(b.outcome, outcome)) return c;
    final base = _base = TrimSceneBase(
      dive: dive,
      outcome: outcome,
      heightCm: body.height,
      bodyMassKg: body.mass,
      sex: body.sex,
    );
    if (sameRig) {
      c.rebase(base.at, modelLeadKg: c.modelLeadKg);
      return c;
    }
    // The old controller may still be listened to by the frame being built
    // over; let it go once that frame is done.
    final old = _controller;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return _controller = TrimTryoutController(
      sceneAt: base.at,
      openingTimestamp: null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);
    final diveAsync = ref.watch(diveProvider(widget.diveId));
    final outcomeAsync = ref.watch(buoyancyTwinProvider(widget.diveId));
    final height = ref.watch(latestDiverHeightProvider).value;
    final mass = ref.watch(latestDiverWeightProvider).value?.weightKg;
    final sex = ref.watch(diverBodyProfileProvider).value?.sex;
    final l10n = context.l10n;

    Widget waiting(Widget child) => TrimWorkbench(
      startSwitch: widget.startSwitch,
      units: units,
      placeholder: child,
    );
    final dive = diveAsync.value;
    if (dive == null) {
      if (diveAsync.isLoading) {
        return waiting(const CircularProgressIndicator());
      }
      return waiting(
        _Message(
          text: diveAsync.hasError
              ? l10n.common_error_tryAgain
              : l10n.trim_calculator_diveMissing,
          onChangeDive: widget.onChangeDive,
        ),
      );
    }

    // AsyncValue.value keeps the last outcome while the model reloads, so
    // the figure stays on screen behind a refresh.
    final outcome = outcomeAsync.value;
    final controller = outcome == null
        ? null
        : _controllerFor(dive, outcome, (height: height, mass: mass, sex: sex));
    final Widget? placeholder;
    if (outcome != null) {
      placeholder = null;
    } else if (outcomeAsync.isLoading) {
      placeholder = const CircularProgressIndicator();
    } else {
      placeholder = Text(
        outcomeAsync.hasError
            ? l10n.common_error_tryAgain
            : l10n.trim_calculator_cannotModel,
        textAlign: TextAlign.center,
      );
    }

    return TrimWorkbench(
      startSwitch: widget.startSwitch,
      units: units,
      controller: controller,
      moments: [
        if (outcome != null)
          for (final s in outcome.result.samples)
            TrimMoment(timestamp: s.timestamp, depthM: s.depthM),
      ],
      caption: l10n.trim_card_caption,
      placeholder: placeholder,
      header: _DiveHeader(
        dive: dive,
        units: units,
        onChangeDive: widget.onChangeDive,
      ),
    );
  }
}

/// The dive shown, in the bar (issues #5028, #5249): its number and site,
/// where the site is and when the dive began, and Change dive.
class _DiveHeader extends StatelessWidget {
  const _DiveHeader({
    required this.dive,
    required this.units,
    required this.onChangeDive,
  });

  final Dive dive;
  final UnitFormatter units;
  final VoidCallback onChangeDive;

  /// The widest the dive's name and place run before they are cut short.
  static const double _maxDetailsWidth = 320;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final when = dive.entryTime ?? dive.dateTime;
    final site = dive.site;
    final parts = [
      if (dive.diveNumber != null) '#${dive.diveNumber}',
      if (site != null && site.name.trim().isNotEmpty) site.name.trim(),
    ];
    final title = parts.isEmpty
        ? units.formatDate(when)
        : parts.join(' \u00B7 ');
    final place = site?.locationString ?? '';
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final whenText = units.formatDateTime(when, l10n: l10n);
    // On a phone the dive takes one line, its place and time a tap away,
    // so the pinned bar leaves room for the divers (issue #5249).
    final details = MediaQuery.sizeOf(context).width < TrimWorkbench.mediumFrom
        ? Tooltip(
            message: [if (place.isNotEmpty) place, whenText].join('\n'),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              if (place.isNotEmpty)
                Text(
                  place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              Text(
                whenText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
            ],
          );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Spacing.s8,
      runSpacing: Spacing.s4,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxDetailsWidth),
          child: details,
        ),
        if (MediaQuery.sizeOf(context).width < TrimWorkbench.mediumFrom)
          IconButton(
            key: TrimDiveStart.changeDiveKey,
            tooltip: l10n.trim_calculator_changeDive,
            onPressed: onChangeDive,
            icon: const Icon(Icons.swap_horiz),
          )
        else
          TextButton.icon(
            key: TrimDiveStart.changeDiveKey,
            onPressed: onChangeDive,
            icon: const Icon(Icons.swap_horiz),
            label: Text(l10n.trim_calculator_changeDive),
          ),
      ],
    );
  }
}

/// A centred line for a state with no figure, with Change dive when another
/// dive would help.
class _Message extends StatelessWidget {
  const _Message({required this.text, this.onChangeDive});

  final String text;
  final VoidCallback? onChangeDive;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (onChangeDive != null) ...[
            const SizedBox(height: Spacing.s12),
            TextButton(
              key: TrimDiveStart.changeDiveKey,
              onPressed: onChangeDive,
              child: Text(context.l10n.trim_calculator_changeDive),
            ),
          ],
        ],
      ),
    ),
  );
}
