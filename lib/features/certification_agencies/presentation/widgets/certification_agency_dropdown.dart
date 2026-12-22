import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_picker_sheet.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/custom_agency_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The agency field shared by the certification and course editors (issue
/// #690). Shows the selected agency; a tap opens the searchable picker with
/// group chips (issue #1648), whose last row creates a custom agency and
/// selects it.
class CertificationAgencyDropdown extends ConsumerStatefulWidget {
  const CertificationAgencyDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    required this.labelText,
    this.isDense = false,
  });

  /// The selected agency id (a built-in enum name or a custom id).
  final String value;
  final ValueChanged<String> onChanged;
  final String labelText;
  final bool isDense;

  @override
  ConsumerState<CertificationAgencyDropdown> createState() =>
      _CertificationAgencyDropdownState();
}

class _CertificationAgencyDropdownState
    extends ConsumerState<CertificationAgencyDropdown> {
  Future<void> _pick() async {
    final picked = await showAgencyPicker(context, selectedId: widget.value);
    if (!mounted || picked == null) return;
    if (picked != kAddCustomAgencyResult) {
      if (picked != widget.value) widget.onChanged(picked);
      return;
    }
    final created = await showCustomAgencyDialog(context);
    if (!mounted) return;
    if (created != null) widget.onChanged(created.id);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(certificationCatalogSyncProvider);
    // A stored agency the picker does not offer (unknown, or another
    // diver's private one) still renders through the catalog's fallback.
    final name = catalog.agency(widget.value).localizedName(context.l10n);
    // A button to screen readers, as the dropdown it replaced was: a tap
    // opens the picker.
    return Semantics(
      button: true,
      child: InkWell(
        onTap: _pick,
        child: InputDecorator(
          isEmpty: false,
          decoration: InputDecoration(
            labelText: widget.labelText,
            prefixIcon: const Icon(Icons.business),
            suffixIcon: const Icon(Icons.arrow_drop_down),
            isDense: widget.isDense,
          ),
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
