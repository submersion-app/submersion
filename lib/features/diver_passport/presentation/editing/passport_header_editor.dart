import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_edit_fields.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_picker.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';
import 'package:submersion/shared/widgets/record_editing/record_field_marks.dart';
import 'package:submersion/shared/widgets/record_editing/reveal_answering.dart';

/// The passport header's editor: the photo, the name, and the dives and
/// time from before Submersion. The rest of the header is worked out from
/// the logbook.
class PassportHeaderEditor extends StatefulWidget {
  const PassportHeaderEditor({super.key, required this.session});

  final EditSession<Diver> session;

  @override
  State<PassportHeaderEditor> createState() => _PassportHeaderEditorState();
}

class _PassportHeaderEditorState extends State<PassportHeaderEditor> {
  EditSession<Diver> get _session => widget.session;

  late final _name = FieldTextBinding<Diver, String>(
    session: _session,
    field: diverNameField,
    format: (v) => v,
    parse: FieldValue<String>.new,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final result = await pickProfilePhoto(
      context: context,
      hasPhoto: _session.valueOf(diverPhotoField) != null,
      allowContacts: false,
    );
    if (result == null || _session.isDisposed) return;
    _session.set(diverPhotoField, result.removed ? null : result.bytes);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Spacing.s16,
        children: [
          Center(
            child: _PhotoButton(diver: _session.working, onTap: _pickPhoto),
          ),
          TextField(
            key: const ValueKey('passport-edit-name'),
            controller: _name.controller,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: l10n.divers_edit_nameLabel,
              prefixIcon: const Icon(Icons.person),
              errorText: diverNameValid(_name.controller.text)
                  ? null
                  : l10n.divers_edit_nameError,
            ),
          ),
          Text(
            l10n.divers_edit_priorExperienceHelp,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          _WholeNumberField(
            session: _session,
            field: diverPriorDivesField,
            label: l10n.divers_edit_priorDivesLabel,
            icon: Icons.waves,
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Spacing.s12,
            children: [
              Expanded(
                child: _WholeNumberField(
                  session: _session,
                  field: diverPriorHoursField,
                  label: l10n.divers_edit_priorHoursLabel,
                  icon: Icons.timer,
                ),
              ),
              Expanded(
                child: _WholeNumberField(
                  session: _session,
                  field: diverPriorMinutesField,
                  label: l10n.divers_edit_priorMinutesLabel,
                  max: 59,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.diver, required this.onTap});

  final Diver diver;
  final VoidCallback onTap;

  static const double _photoRadius = 48;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: context.l10n.profilePhoto_sheet_title,
      child: InkWell(
        key: const ValueKey('passport-edit-photo'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          children: [
            ProfileAvatar(
              photo: diver.photo,
              initials: diver.initials,
              radius: _photoRadius,
              textStyle: theme.textTheme.headlineMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            PositionedDirectional(
              bottom: 0,
              end: 0,
              child: ExcludeSemantics(
                child: CircleAvatar(
                  radius: Spacing.s16,
                  backgroundColor: theme.colorScheme.primary,
                  child: Icon(
                    Icons.camera_alt,
                    size: Spacing.s16,
                    color: theme.colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A whole number of zero or more, up to [max]. Blank is none; any other
/// text keeps the last value and holds the card open until it is fixed.
class _WholeNumberField extends StatefulWidget {
  const _WholeNumberField({
    required this.session,
    required this.field,
    required this.label,
    this.icon,
    this.max,
  });

  final EditSession<Diver> session;
  final EditField<Diver, int?> field;
  final String label;
  final IconData? icon;
  final int? max;

  @override
  State<_WholeNumberField> createState() => _WholeNumberFieldState();
}

class _WholeNumberFieldState extends State<_WholeNumberField>
    with
        RevealAnswering<_WholeNumberField>,
        RecordFieldMarks<Diver, _WholeNumberField> {
  late final _binding = FieldTextBinding<Diver, int?>(
    session: widget.session,
    field: widget.field,
    format: (v) => v == null ? '' : formatDecimalForInput(v.toDouble()),
    parse: _parse,
    onUnreadableChanged: reportUnreadable,
  );

  FieldInput<int?> _parse(String text) =>
      switch (readNumber(text, integer: true, allowNegative: false)) {
        NumberBlank() => const FieldValue<int?>(null),
        NumberInvalid() => const FieldUnreadable<int?>(),
        NumberValue(:final value) =>
          widget.max != null && value > widget.max!
              ? const FieldUnreadable<int?>()
              : FieldValue<int?>(value.round()),
      };

  @override
  String get markCardId => widget.field.cardId;

  @override
  String get markFieldId => widget.field.id;

  @override
  void dispose() {
    _binding.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _binding.controller,
      builder: (context, _) => TextField(
        key: ValueKey('passport-edit-${widget.field.id}'),
        controller: _binding.controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: widget.label,
          prefixIcon: widget.icon == null ? null : Icon(widget.icon),
          errorMaxLines: 3,
          errorText: _parse(_binding.controller.text) is FieldUnreadable<int?>
              ? context.l10n.divers_edit_priorInvalidNumber
              : null,
        ),
      ),
    );
  }
}
