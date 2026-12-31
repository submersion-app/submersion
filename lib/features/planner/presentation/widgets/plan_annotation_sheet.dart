import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// What the note sheet returns: the note to keep, or that it was deleted.
sealed class PlanAnnotationSheetResult {
  const PlanAnnotationSheetResult();
}

class PlanAnnotationSaved extends PlanAnnotationSheetResult {
  final PlanAnnotation annotation;
  const PlanAnnotationSaved(this.annotation);
}

class PlanAnnotationDeleted extends PlanAnnotationSheetResult {
  const PlanAnnotationDeleted();
}

/// Opens the sheet that adds or edits a plan note (issue #3533). With
/// [existing] it edits that note and offers Delete; otherwise it starts a new
/// note at [seconds] and [depthMeters]. Returns null on cancel.
Future<PlanAnnotationSheetResult?> showPlanAnnotationSheet(
  BuildContext context, {
  PlanAnnotation? existing,
  int seconds = 0,
  double depthMeters = 0,
  required UnitFormatter units,
}) {
  final initial =
      existing ??
      PlanAnnotation(
        id: const Uuid().v4(),
        runtimeSeconds: seconds,
        depthMeters: depthMeters,
        tag: '',
      );
  return showModalBottomSheet<PlanAnnotationSheetResult>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => PlanAnnotationSheet(
      initial: initial,
      editing: existing != null,
      units: units,
    ),
  );
}

class PlanAnnotationSheet extends StatefulWidget {
  const PlanAnnotationSheet({
    super.key,
    required this.initial,
    required this.editing,
    required this.units,
  });

  final PlanAnnotation initial;
  final bool editing;
  final UnitFormatter units;

  @override
  State<PlanAnnotationSheet> createState() => _PlanAnnotationSheetState();
}

class _PlanAnnotationSheetState extends State<PlanAnnotationSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _tag = TextEditingController(text: widget.initial.tag);
  late final _description = TextEditingController(
    text: widget.initial.description,
  );
  late final String _initialTime = formatRoundedForInput(
    widget.initial.runtimeSeconds / 60,
    1,
  );
  late final String _initialDepth = formatRoundedForInput(
    widget.units.convertDepth(widget.initial.depthMeters),
    1,
  );
  late final _time = TextEditingController(text: _initialTime);
  late final _depth = TextEditingController(text: _initialDepth);
  late PlanAnnotationIcon? _icon = widget.initial.icon;

  @override
  void dispose() {
    _tag.dispose();
    _description.dispose();
    _time.dispose();
    _depth.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    // A field left as it was keeps the exact value: the text is rounded for
    // display, and saving the rounding would move the note.
    final initial = widget.initial;
    // The validator passed, so both fields hold a number.
    double read(TextEditingController field) =>
        switch (readNumber(field.text, allowNegative: false)) {
          NumberValue(:final value) => value,
          NumberBlank() || NumberInvalid() => 0,
        };
    final seconds = _time.text == _initialTime
        ? initial.runtimeSeconds
        : (read(_time) * 60).round();
    final depthMeters = _depth.text == _initialDepth
        ? initial.depthMeters
        : widget.units.depthToMeters(read(_depth));
    final annotation = initial.copyWith(
      tag: _tag.text.trim(),
      description: _description.text.trim(),
      runtimeSeconds: seconds,
      depthMeters: depthMeters,
      icon: _icon,
      clearIcon: _icon == null,
    );
    Navigator.of(
      context,
    ).pop<PlanAnnotationSheetResult>(PlanAnnotationSaved(annotation));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final validator = numberValidator(
      context,
      required: true,
      allowNegative: false,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Spacing.s20,
        0,
        Spacing.s20,
        Spacing.s20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.editing
                    ? l10n.planAnnotation_sheet_editTitle
                    : l10n.planAnnotation_sheet_addTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: Spacing.s16),
              TextFormField(
                key: const ValueKey('planAnnotation_tag'),
                controller: _tag,
                autofocus: !widget.editing,
                maxLength: PlanAnnotation.maxTagLength,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.planAnnotation_field_tag,
                  hintText: l10n.planAnnotation_field_tagHint,
                ),
                validator: (text) => (text ?? '').trim().isEmpty
                    ? l10n.planAnnotation_field_tagRequired
                    : null,
              ),
              const SizedBox(height: Spacing.s8),
              Text(
                l10n.planAnnotation_field_icon,
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: Spacing.s8),
              Wrap(
                spacing: Spacing.s8,
                runSpacing: Spacing.s8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('planAnnotation_icon_none'),
                    label: Text(l10n.planAnnotation_icon_none),
                    selected: _icon == null,
                    onSelected: (_) => setState(() => _icon = null),
                  ),
                  for (final icon in PlanAnnotationIcon.values)
                    ChoiceChip(
                      key: ValueKey('planAnnotation_icon_${icon.name}'),
                      avatar: Icon(planAnnotationIconData(icon)),
                      label: Text(planAnnotationIconLabel(l10n, icon)),
                      selected: _icon == icon,
                      onSelected: (_) => setState(() => _icon = icon),
                    ),
                ],
              ),
              const SizedBox(height: Spacing.s16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const ValueKey('planAnnotation_time'),
                      controller: _time,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: numberInputFormatters(),
                      decoration: InputDecoration(
                        labelText: l10n.planAnnotation_field_time,
                      ),
                      validator: validator,
                    ),
                  ),
                  const SizedBox(width: Spacing.s16),
                  Expanded(
                    child: TextFormField(
                      key: const ValueKey('planAnnotation_depth'),
                      controller: _depth,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: numberInputFormatters(),
                      decoration: InputDecoration(
                        labelText: l10n.planAnnotation_field_depth,
                        suffixText: widget.units.depthSymbol,
                      ),
                      validator: validator,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.s16),
              TextFormField(
                key: const ValueKey('planAnnotation_description'),
                controller: _description,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: l10n.planAnnotation_field_description,
                ),
              ),
              const SizedBox(height: Spacing.s16),
              Row(
                children: [
                  if (widget.editing)
                    TextButton.icon(
                      key: const ValueKey('planAnnotation_delete'),
                      onPressed: () =>
                          Navigator.of(context).pop<PlanAnnotationSheetResult>(
                            const PlanAnnotationDeleted(),
                          ),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(l10n.common_action_delete),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.common_action_cancel),
                  ),
                  const SizedBox(width: Spacing.s8),
                  FilledButton(
                    key: const ValueKey('planAnnotation_save'),
                    onPressed: _submit,
                    child: Text(
                      widget.editing
                          ? l10n.common_action_save
                          : l10n.planAnnotation_action_add,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
