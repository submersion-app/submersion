import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certification_agencies/domain/agency_picker_filter.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_filter_bar.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_swatch.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What [showAgencyPicker] returns when the diver chose to add a custom
/// agency rather than pick one.
const String kAddCustomAgencyResult = '__addCustomAgency__';

/// Below this window width the picker is a bottom sheet, at or above it a
/// centred dialog, so a desktop window does not stretch rows edge to edge.
const double _wideBreakpoint = 600;

/// The dialog form's largest size: wide enough for a long full name on one
/// line, short enough to leave the editor visible around it.
const double _dialogMaxWidth = 520;
const double _dialogMaxHeight = 680;

/// Side of the logo or monogram tile in each row, as on the agencies page.
const double _logoBox = 40;

/// The badge text size inside a [_logoBox] tile, as on the agencies page.
const double _badgeFontSize = 12;

/// Picks one agency (issue #1648): the id of a built-in or custom agency,
/// [kAddCustomAgencyResult], or null when dismissed. With [offerOther] off
/// it leaves out Other, for a list of agencies by name (issue #5661).
Future<String?> showAgencyPicker(
  BuildContext context, {
  required String selectedId,
  bool offerOther = true,
}) => _showPicker<String>(
  context,
  (scroll) => _AgencyPickerBody(
    selected: {selectedId},
    multi: false,
    offerOther: offerOther,
    scroll: scroll,
  ),
);

/// Picks several built-in agencies, for a currency rule; null when
/// dismissed. Custom agencies are not offered: a rule holds built-ins only.
Future<Set<CertificationAgency>?> showAgencyMultiPicker(
  BuildContext context, {
  required Set<CertificationAgency> selected,
}) async {
  final ids = await _showPicker<Set<String>>(
    context,
    (scroll) => _AgencyPickerBody(
      selected: {for (final a in selected) a.name},
      multi: true,
      scroll: scroll,
    ),
  );
  if (ids == null) return null;
  return {for (final id in ids) ?CertificationAgency.fromId(id)};
}

Future<T?> _showPicker<T>(
  BuildContext context,
  Widget Function(ScrollController? scroll) body,
) {
  if (MediaQuery.sizeOf(context).width >= _wideBreakpoint) {
    return showDialog<T>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: _dialogMaxWidth,
            maxHeight: _dialogMaxHeight,
          ),
          child: body(null),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Padding(
      // Lifted by the keyboard once the diver taps the search field.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scroll) => body(scroll),
      ),
    ),
  );
}

class _AgencyPickerBody extends ConsumerStatefulWidget {
  const _AgencyPickerBody({
    required this.selected,
    required this.multi,
    required this.scroll,
    this.offerOther = true,
  });

  final Set<String> selected;
  final bool multi;
  final bool offerOther;
  final ScrollController? scroll;

  @override
  ConsumerState<_AgencyPickerBody> createState() => _AgencyPickerBodyState();
}

class _AgencyPickerBodyState extends ConsumerState<_AgencyPickerBody> {
  late Set<String> _selected = {...widget.selected};
  String _query = '';
  AgencyGroup? _group;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalog = ref.watch(certificationCatalogSyncProvider);
    final s = filterAgencies(
      catalog.agencies,
      query: _query,
      group: _group,
      labelOf: (e) => e.localizedName(l10n),
    );
    final multi = widget.multi;
    final yours = multi ? const <AgencyEntry>[] : s.yours;
    // A currency rule may name Other, so the multi picker keeps it.
    final other = widget.offerOther ? s.other : null;
    final nothing = yours.isEmpty && s.builtIn.isEmpty && other == null;

    final items = <Widget>[
      if (nothing)
        Padding(
          padding: const EdgeInsets.all(Spacing.s16),
          child: Text(
            l10n.certificationAgencies_picker_noMatch,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      if (yours.isNotEmpty) ...[
        _SectionHeader(l10n.certificationAgencies_section_yours),
        for (final e in yours) _row(e),
      ],
      if (s.builtIn.isNotEmpty) ...[
        if (yours.isNotEmpty)
          _SectionHeader(l10n.certificationAgencies_section_builtIn),
        for (final e in s.builtIn) _row(e),
      ],
      if (other != null) _row(other),
      if (!multi)
        ListTile(
          key: const ValueKey('agency-picker-add'),
          leading: const Icon(Icons.add),
          title: Text(
            l10n.certificationAgencies_addCustomAgency,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
          onTap: () => Navigator.of(context).pop(kAddCustomAgencyResult),
        ),
    ];

    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              multi
                  ? l10n.certificationAgencies_picker_chooseAgencies
                  : l10n.certificationAgencies_picker_title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          AgencyFilterBar(
            group: _group,
            autofocus: false,
            onQuery: (q) => setState(() => _query = q),
            onGroup: (g) => setState(() => _group = g),
          ),
          const SizedBox(height: Spacing.s8),
          Flexible(
            child: ListView(
              controller: widget.scroll,
              shrinkWrap: widget.scroll == null,
              children: items,
            ),
          ),
          if (multi)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () =>
                        Navigator.of(context).pop(Set<String>.of(_selected)),
                    child: Text(l10n.common_action_done),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(AgencyEntry e) {
    final l10n = context.l10n;
    final on = _selected.contains(e.id);
    final full = e.builtIn?.fullName ?? '';
    // Custom agencies and Other keep the colour swatch the agencies page
    // gives them; a named built-in shows its logo or monogram.
    final Widget leading = e.hasMark
        ? AgencyLogoTile(
            agency: e,
            width: _logoBox,
            height: _logoBox,
            radius: Radii.r8,
            badgeFontSize: _badgeFontSize,
          )
        : SizedBox(
            width: _logoBox,
            child: Center(
              child: AgencySwatch(
                primary: e.primaryColor,
                secondary: e.secondaryColor,
              ),
            ),
          );
    final title = Text(e.localizedName(l10n));
    final subtitle = full.isEmpty ? null : Text(full);
    final key = ValueKey('agency-picker-row-${e.id}');
    if (widget.multi) {
      return CheckboxListTile(
        key: key,
        value: on,
        secondary: leading,
        title: title,
        subtitle: subtitle,
        onChanged: (_) => setState(
          () => _selected = on
              ? ({..._selected}..remove(e.id))
              : {..._selected, e.id},
        ),
      );
    }
    return ListTile(
      key: key,
      selected: on,
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: on ? const Icon(Icons.check) : null,
      onTap: () => Navigator.of(context).pop(e.id),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        Spacing.s8,
      ),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}
