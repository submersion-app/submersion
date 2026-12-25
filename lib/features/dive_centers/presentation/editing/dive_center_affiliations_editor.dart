import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_picker_sheet.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/custom_agency_dialog.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';

/// The agencies offered as chips; More agencies offers the rest.
const List<String> diveCenterAffiliationChoices = [
  'PADI',
  'SSI',
  'NAUI',
  'SDI/TDI',
  'GUE',
  'RAID',
  'BSAC',
  'CMAS',
  'FFESSM',
  'IANTD',
  'PSAI',
];

/// The longest number an agency's field takes.
const int _numberMaxLength = 40;

/// The affiliations of a dive centre (issue #5661): a chip for each usual
/// agency and for any other one chosen, a chip that opens every agency the
/// app knows, and for each chosen agency the number it gives the centre.
class DiveCenterAffiliationsEditor extends ConsumerWidget {
  const DiveCenterAffiliationsEditor({super.key, required this.session});

  final EditSession<DiveCenter> session;

  /// The affiliations as they would be saved, so one that only a typed
  /// number keeps is chosen too ([diveCenterAffiliationNumberField]).
  List<String> get _affiliations => session.working.affiliations;

  /// Chooses [affiliation] or drops it. The number typed for one dropped is
  /// no longer a change to save, so it is kept as a note of the sitting and
  /// put back when the agency is chosen again.
  void _choose(String affiliation, {required bool chosen}) {
    final current = _affiliations;
    if (current.contains(affiliation) == chosen) return;
    final number = diveCenterAffiliationNumberField(affiliation);
    if (chosen) {
      final typed = session.recall<String>(number.id);
      if (typed != null) session.set(number, typed);
    } else {
      final typed = session.valueOf(number);
      final stored = number.read(session.stored);
      session.remember(number.id, number.same(typed, stored) ? null : typed);
      session.set(number, stored);
    }
    session.set(diveCenterAffiliationsField, [
      for (final a in current)
        if (a != affiliation) a,
      if (chosen) affiliation,
    ]);
  }

  Future<void> _pickMore(BuildContext context, WidgetRef ref) async {
    final picked = await showAgencyPicker(
      context,
      selectedId: '',
      offerOther: false,
    );
    if (picked == null || !context.mounted) return;
    final String name;
    if (picked == kAddCustomAgencyResult) {
      final created = await showCustomAgencyDialog(context);
      if (created == null) return;
      name = created.name;
    } else {
      name = ref.read(certificationCatalogSyncProvider).agency(picked).name;
    }
    final affiliation = _affiliationNamed(name);
    if (affiliation.isNotEmpty) _choose(affiliation, chosen: true);
  }

  /// An agency's name as an affiliation. Affiliations are stored separated
  /// by commas, so a name that holds one would come back as two.
  static String _affiliationNamed(String name) =>
      name.replaceAll(RegExp(r'[,\s]+'), ' ').trim();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final affiliations = _affiliations;
        final shown = {...diveCenterAffiliationChoices, ...affiliations};
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.diveCenters_hint_affiliationsDescription,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: Spacing.s8),
            Wrap(
              spacing: Spacing.s8,
              runSpacing: Spacing.s8,
              children: [
                for (final affiliation in shown)
                  FilterChip(
                    label: Text(affiliation),
                    selected: affiliations.contains(affiliation),
                    onSelected: (chosen) =>
                        _choose(affiliation, chosen: chosen),
                  ),
                ActionChip(
                  key: const ValueKey('dive-center-edit-more-agencies'),
                  avatar: const Icon(Icons.add),
                  label: Text(l10n.diveCenters_action_moreAgencies),
                  onPressed: () => _pickMore(context, ref),
                ),
              ],
            ),
            for (final affiliation in shown)
              if (affiliations.contains(affiliation))
                Padding(
                  key: ValueKey('affiliation-number-row-$affiliation'),
                  padding: const EdgeInsets.only(top: Spacing.s16),
                  child: _AffiliationNumberField(
                    session: session,
                    affiliation: affiliation,
                  ),
                ),
          ],
        );
      },
    );
  }
}

/// The number one agency gives the centre.
class _AffiliationNumberField extends StatefulWidget {
  const _AffiliationNumberField({
    required this.session,
    required this.affiliation,
  });

  final EditSession<DiveCenter> session;
  final String affiliation;

  @override
  State<_AffiliationNumberField> createState() =>
      _AffiliationNumberFieldState();
}

class _AffiliationNumberFieldState extends State<_AffiliationNumberField> {
  late final _number = FieldTextBinding<DiveCenter, String>(
    session: widget.session,
    field: diveCenterAffiliationNumberField(widget.affiliation),
    format: (v) => v,
    parse: FieldValue<String>.new,
  );

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: ValueKey('dive-center-edit-affiliation-number-${widget.affiliation}'),
    controller: _number.controller,
    inputFormatters: [LengthLimitingTextInputFormatter(_numberMaxLength)],
    decoration: InputDecoration(
      labelText: context.l10n.diveCenters_field_affiliationNumber(
        widget.affiliation,
      ),
    ),
  );
}
