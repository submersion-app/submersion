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
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Trim Calculator's From a dive (issue #5028): a logged dive's rig,
/// [diveId] when the dive page's Check trim opens it, else the diver's
/// latest dive; Change dive picks another. Nothing here is saved.
class TrimDiveStart extends ConsumerStatefulWidget {
  const TrimDiveStart({super.key, this.diveId});

  final String? diveId;

  static const changeDiveKey = ValueKey('trim-calculator-change-dive');
  static const resetKey = ValueKey('trim-calculator-reset');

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
    if (id != null) {
      return _DiveTrim(
        key: ValueKey(id),
        diveId: id,
        onChangeDive: _changeDive,
      );
    }
    return ref
        .watch(trimCalculatorLatestDiveIdProvider)
        .when(
          data: (latest) => latest == null
              ? _Message(text: context.l10n.trim_calculator_noDives)
              : _DiveTrim(
                  key: ValueKey(latest),
                  diveId: latest,
                  onChangeDive: _changeDive,
                ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _Message(text: context.l10n.common_error_tryAgain),
        );
  }
}

/// One dive in the calculator: its name and Change dive, then the figure
/// and its controls once the buoyancy model has an outcome.
class _DiveTrim extends ConsumerStatefulWidget {
  const _DiveTrim({
    super.key,
    required this.diveId,
    required this.onChangeDive,
  });

  final String diveId;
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

    final dive = diveAsync.value;
    if (dive == null) {
      if (diveAsync.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (diveAsync.hasError) {
        return _Message(
          text: l10n.common_error_tryAgain,
          onChangeDive: widget.onChangeDive,
        );
      }
      return _Message(
        text: l10n.trim_calculator_diveMissing,
        onChangeDive: widget.onChangeDive,
      );
    }

    // AsyncValue.value keeps the last outcome while the model reloads, so
    // the figure stays on screen behind a refresh.
    final outcome = outcomeAsync.value;
    final Widget body;
    TrimTryoutController? controller;
    if (outcome != null) {
      controller = _controllerFor(dive, outcome, (
        height: height,
        mass: mass,
        sex: sex,
      ));
      body = TrimTryoutView(
        controller: controller,
        caption: l10n.trim_card_caption,
        moments: [
          for (final s in outcome.result.samples)
            TrimMoment(timestamp: s.timestamp, depthM: s.depthM),
        ],
        units: units,
      );
    } else if (outcomeAsync.isLoading) {
      body = const Padding(
        padding: EdgeInsets.all(Spacing.s32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (outcomeAsync.hasError) {
      body = Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Text(l10n.common_error_tryAgain),
      );
    } else {
      body = Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Text(l10n.trim_calculator_cannotModel),
      );
    }

    return TrimStartScroll(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: _DiveHeader(
            dive: dive,
            units: units,
            onChangeDive: widget.onChangeDive,
            onReset: controller?.reset,
          ),
        ),
        const SizedBox(height: Spacing.s12),
        body,
      ],
    );
  }
}

/// The dive shown (issue #5028): its number and site, where the site is,
/// and when the dive began, with Change dive and Reset.
class _DiveHeader extends StatelessWidget {
  const _DiveHeader({
    required this.dive,
    required this.units,
    required this.onChangeDive,
    required this.onReset,
  });

  final Dive dive;
  final UnitFormatter units;
  final VoidCallback onChangeDive;

  /// Puts every try-out change back; null until the figure shows.
  final VoidCallback? onReset;

  /// From this width the actions sit at the right of the dive's name.
  static const double _actionsBesideWidth = 560;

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
    final title = parts.isEmpty ? units.formatDate(when) : parts.join(' · ');
    final place = site?.locationString ?? '';
    final small = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final actions = Wrap(
      spacing: Spacing.s8,
      runSpacing: Spacing.s4,
      children: [
        OutlinedButton.icon(
          key: TrimDiveStart.changeDiveKey,
          onPressed: onChangeDive,
          icon: const Icon(Icons.swap_horiz),
          label: Text(l10n.trim_calculator_changeDive),
        ),
        if (onReset case final reset?)
          OutlinedButton.icon(
            key: TrimDiveStart.resetKey,
            onPressed: reset,
            icon: const Icon(Icons.restart_alt),
            label: Text(l10n.trim_tryout_reset),
          ),
      ],
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        if (place.isNotEmpty) Text(place, style: small),
        Text(units.formatDateTime(when, l10n: l10n), style: small),
      ],
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final icon = Icon(
              Icons.scuba_diving,
              color: theme.colorScheme.primary,
            );
            if (constraints.maxWidth >= _actionsBesideWidth) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  icon,
                  const SizedBox(width: Spacing.s12),
                  Expanded(child: details),
                  const SizedBox(width: Spacing.s12),
                  actions,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    icon,
                    const SizedBox(width: Spacing.s12),
                    Expanded(child: details),
                  ],
                ),
                const SizedBox(height: Spacing.s12),
                actions,
              ],
            );
          },
        ),
      ),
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
