import 'package:flutter/material.dart';

import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_edit_fields.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/text_keeping_caret.dart';

/// The optional card number of one extra credential row (issue #5734),
/// kept in [certificationCredentialCardNumbersField] under [agency]. Mount
/// it under a key that names the agency, so a change of agency shows that
/// agency's number.
class CredentialCardNumberField extends StatefulWidget {
  const CredentialCardNumberField({
    super.key,
    required this.session,
    required this.agency,
  });

  final EditSession<Certification> session;

  /// The agency id the number is kept under.
  final String agency;

  @override
  State<CredentialCardNumberField> createState() =>
      _CredentialCardNumberFieldState();
}

class _CredentialCardNumberFieldState extends State<CredentialCardNumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: _stored ?? '',
  );

  /// The text this field last showed or was given, so a move of the caret
  /// is not an edit.
  late String _lastText = _controller.text;

  EditSession<Certification> get _session => widget.session;

  String? get _stored =>
      _session.valueOf(certificationCredentialCardNumbersField)[widget.agency];

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _session.addListener(_resync);
  }

  void _onTextChanged() {
    final text = _controller.text;
    if (text == _lastText) return;
    _lastText = text;
    _session.set(
      certificationCredentialCardNumbersField,
      setCredentialCardNumber(
        _session.valueOf(certificationCredentialCardNumbersField),
        widget.agency,
        text,
      ),
    );
  }

  /// Shows the session's number again unless the text already reads as it,
  /// so a number the editor moved to this agency appears here.
  void _resync() {
    final stored = _stored ?? '';
    if (_controller.text.trim() == stored) return;
    _lastText = stored;
    _controller.replaceTextKeepingCaret(stored);
  }

  @override
  void dispose() {
    _session.removeListener(_resync);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final agencyName = context.certificationCatalog
        .agency(widget.agency)
        .localizedName(l10n);
    return TextField(
      controller: _controller,
      decoration: InputDecoration(
        // Names the agency, so it does not read as the card's own number.
        labelText: l10n.certifications_detail_label_credentialCardNumber(
          agencyName,
        ),
        prefixIcon: const Icon(Icons.numbers),
        hintText: l10n.certifications_edit_hint_cardNumber,
        isDense: true,
      ),
    );
  }
}
