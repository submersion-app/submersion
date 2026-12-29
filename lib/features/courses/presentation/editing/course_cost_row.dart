import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/editing/course_edit_fields.dart';
import 'package:submersion/features/courses/presentation/providers/course_trip_cost_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';
import 'package:submersion/shared/widgets/record_editing/record_field_marks.dart';
import 'package:submersion/shared/widgets/record_editing/reveal_answering.dart';

/// The Details card's cost (issue #5912): what the diver paid for the
/// course, and its currency, side by side as the gear editor's price is.
/// A blank cost is none; text that is not a number, or is below zero,
/// keeps the last value and holds the card open until it is fixed.
class CourseCostRow extends ConsumerStatefulWidget {
  const CourseCostRow({super.key, required this.session});

  final EditSession<Course> session;

  @override
  ConsumerState<CourseCostRow> createState() => _CourseCostRowState();
}

class _CourseCostRowState extends ConsumerState<CourseCostRow>
    with
        RevealAnswering<CourseCostRow>,
        RecordFieldMarks<Course, CourseCostRow> {
  late final FieldTextBinding<Course, double?> _cost =
      FieldTextBinding<Course, double?>(
        session: widget.session,
        field: courseCostField,
        format: (v) => v == null ? '' : formatDecimalForInput(v),
        parse: (text) => switch (readNumber(text, allowNegative: false)) {
          NumberBlank() => const FieldValue<double?>(null),
          NumberInvalid() => const FieldUnreadable<double?>(),
          NumberValue(:final value) => FieldValue<double?>(value),
        },
        onUnreadableChanged: reportUnreadable,
      );

  @override
  String get markCardId => courseCostField.cardId;

  @override
  String get markFieldId => courseCostField.id;

  @override
  void dispose() {
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fallback = ref.watch(defaultCurrencyProvider);
    // Paid trip cost lines set the cost (issue #5959): what is typed here is
    // kept but not counted.
    final setByTrip =
        ref
            .watch(courseTripCostsProvider(widget.session.stored.id))
            .value
            ?.paid
            .isEmpty ==
        false;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.session, _cost.controller]),
      builder: (context, _) {
        final currency = widget.session.valueOf(courseCostCurrencyField);
        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                key: const ValueKey('course-edit-cost'),
                controller: _cost.controller,
                inputFormatters: numberInputFormatters(),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: l10n.courses_field_cost,
                  prefixIcon: const Icon(Icons.payments_outlined),
                  // The field is two thirds of a phone's row: the message
                  // wraps rather than losing the separator it names.
                  errorMaxLines: 3,
                  errorText: invalidNumberText(
                    context,
                    _cost.controller.text,
                    allowNegative: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              // None is the diver's default, shown as such; the picker's
              // default entry takes a chosen currency back to it.
              child: CurrencyPickerField(
                key: const ValueKey('course-edit-cost-currency'),
                value: currency,
                inheritLabel: l10n.courses_field_costCurrencyDefault(fallback),
                label: l10n.courses_field_costCurrency,
                onChanged: (code) =>
                    widget.session.set(courseCostCurrencyField, code),
              ),
            ),
          ],
        );
        if (!setByTrip) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            row,
            const SizedBox(height: Spacing.s8),
            Text(
              l10n.courses_costSetByTrip,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    );
  }
}
