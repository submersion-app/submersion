import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_label.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// How to reach the diver: the contact details from their profile. A detail
/// left empty is not listed.
///
/// Sex and birth year are left out on purpose: the profile asks for them
/// only to estimate body composition, and this page is shown to others.
class PassportPersonalDetails extends StatelessWidget {
  final Diver diver;

  const PassportPersonalDetails({super.key, required this.diver});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final details = [
      (passportLabel(context, (l) => l.divers_edit_emailLabel), diver.email),
      (passportLabel(context, (l) => l.divers_edit_phoneLabel), diver.phone),
      (passportLabel(context, (l) => l.buddyShare_social), diver.socialHandle),
    ].where((d) => (d.$2 ?? '').trim().isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s8,
      children: [
        RecordCardHeader(title: l10n.settings_profileHub_personalInfo),
        if (details.isEmpty) Text(l10n.common_placeholder_notSet),
        for (final (label, value) in details)
          PassportField(label: label, value: value!.trim()),
      ],
    );
  }
}
