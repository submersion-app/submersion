import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

/// The certification page's Passport card as it reads: whether the diver
/// passport shows the card. The switch is changed by editing the card.
class CertificationPassportSection extends StatelessWidget {
  const CertificationPassportSection({super.key, required this.shown});

  final bool shown;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = l10n.certifications_detail_sectionTitle_passport;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                RecordCardPencil(cardTitle: title),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.certifications_detail_toggle_showInPassport),
              value: shown,
              onChanged: null,
            ),
          ],
        ),
      ),
    );
  }
}
