import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_edit_fields.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';

/// The Personal info card's editor: email, phone and social handle.
class PassportPersonalInfoEditor extends StatefulWidget {
  const PassportPersonalInfoEditor({super.key, required this.session});

  final EditSession<Diver> session;

  @override
  State<PassportPersonalInfoEditor> createState() =>
      _PassportPersonalInfoEditorState();
}

class _PassportPersonalInfoEditorState
    extends State<PassportPersonalInfoEditor> {
  late final _email = _bind(diverEmailField);
  late final _phone = _bind(diverPhoneField);
  late final _social = _bind(diverSocialHandleField);

  FieldTextBinding<Diver, String?> _bind(EditField<Diver, String?> field) =>
      FieldTextBinding<Diver, String?>(
        session: widget.session,
        field: field,
        format: (v) => v ?? '',
        parse: FieldValue<String?>.new,
      );

  @override
  void dispose() {
    _email.dispose();
    _phone.dispose();
    _social.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Spacing.s16,
        children: [
          TextField(
            key: const ValueKey('passport-edit-email'),
            controller: _email.controller,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: l10n.divers_edit_emailLabel,
              prefixIcon: const Icon(Icons.email),
              errorText: diverEmailValid(_email.controller.text)
                  ? null
                  : l10n.divers_edit_emailError,
            ),
          ),
          TextField(
            key: const ValueKey('passport-edit-phone'),
            controller: _phone.controller,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: l10n.divers_edit_phoneLabel,
              prefixIcon: const Icon(Icons.phone),
            ),
          ),
          TextField(
            key: const ValueKey('passport-edit-social'),
            controller: _social.controller,
            decoration: InputDecoration(
              labelText: l10n.buddyShare_social,
              prefixIcon: const Icon(Icons.alternate_email),
            ),
          ),
        ],
      ),
    );
  }
}
