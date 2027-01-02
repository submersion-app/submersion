import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_groups.dart';
import 'package:submersion/features/equipment/domain/services/equipment_type_search.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

export 'package:submersion/features/equipment/presentation/widgets/equipment_type_field.dart';

/// The English labels search always matches, whatever the interface
/// language: many divers know their gear by its English name.
final AppLocalizations _english = lookupAppLocalizations(const Locale('en'));

/// The widest the desktop dialog grows, as the currency picker's.
const double _dialogWidth = 480;

/// The tallest the desktop dialog grows.
const double _dialogMaxHeight = 600;

/// How much of the screen the phone sheet takes, keyboard permitting.
const double _sheetHeightFactor = 0.85;

/// What the single picker returned: [type] is null when the diver picked
/// the None entry.
class EquipmentTypeChoice {
  const EquipmentTypeChoice(this.type);

  final EquipmentType? type;
}

/// Opens the grouped, searchable type picker (#5248) for one type.
///
/// A sheet below the desktop breakpoint, a dialog above it. With
/// [noneLabel], an entry with that label leads the list and returns a choice
/// with no type. With [onSuggest], a search that finds nothing offers the
/// Suggest a category link, which closes the picker and calls it with the
/// search text. Neither the list nor a search shows a [hidden] type. Returns
/// null when the picker is dismissed.
Future<EquipmentTypeChoice?> showEquipmentTypePicker(
  BuildContext context, {
  required String title,
  required EquipmentType? selected,
  String? noneLabel,
  ValueChanged<String>? onSuggest,
  Set<EquipmentType> hidden = const {},
}) => showEquipmentTypeFrame<EquipmentTypeChoice>(
  context,
  (asSheet) => _EquipmentTypePicker(
    title: title,
    selected: selected,
    noneLabel: noneLabel,
    onSuggest: onSuggest,
    multi: null,
    hidden: hidden,
    autofocusSearch: !asSheet,
    asSheet: asSheet,
  ),
);

/// Opens the type picker for a set of types, ticked on and off and returned
/// on Done. Neither the list nor a search shows a [hidden] type. Returns null
/// when the picker is cancelled or dismissed.
Future<Set<EquipmentType>?> showEquipmentTypesPicker(
  BuildContext context, {
  required String title,
  required Set<EquipmentType> selected,
  ValueChanged<String>? onSuggest,
  Set<EquipmentType> hidden = const {},
}) => showEquipmentTypeFrame<Set<EquipmentType>>(
  context,
  (asSheet) => _EquipmentTypePicker(
    title: title,
    selected: null,
    noneLabel: null,
    onSuggest: onSuggest,
    multi: selected,
    hidden: hidden,
    autofocusSearch: !asSheet,
    asSheet: asSheet,
  ),
);

/// The frame the pickers of gear types and a type's own settings open in: a
/// sheet below the desktop breakpoint, a dialog above it.
Future<T?> showEquipmentTypeFrame<T>(
  BuildContext context,
  Widget Function(bool asSheet) picker,
) {
  if (ResponsiveBreakpoints.isDesktop(context)) {
    return showDialog<T>(
      context: context,
      builder: (dialogContext) {
        final height = math.min(
          MediaQuery.sizeOf(dialogContext).height * 0.7,
          _dialogMaxHeight,
        );
        return Dialog(
          child: SizedBox(
            width: _dialogWidth,
            height: height,
            child: picker(false),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      final keyboard = media.viewInsets.bottom;
      // The search field and the first rows stay above the keyboard.
      final height = math.min(
        media.size.height * _sheetHeightFactor,
        media.size.height - keyboard,
      );
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SizedBox(height: height, child: picker(true)),
      );
    },
  );
}

class _EquipmentTypePicker extends StatefulWidget {
  const _EquipmentTypePicker({
    required this.title,
    required this.selected,
    required this.noneLabel,
    required this.onSuggest,
    required this.multi,
    this.hidden = const {},
    required this.autofocusSearch,
    required this.asSheet,
  });

  final String title;
  final EquipmentType? selected;
  final String? noneLabel;
  final ValueChanged<String>? onSuggest;

  /// The starting set when ticking several types; null for a single pick.
  final Set<EquipmentType>? multi;
  final Set<EquipmentType> hidden;
  final bool autofocusSearch;
  final bool asSheet;

  @override
  State<_EquipmentTypePicker> createState() => _EquipmentTypePickerState();
}

class _EquipmentTypePickerState extends State<_EquipmentTypePicker> {
  final GlobalKey _selectedRow = GlobalKey();
  late Set<EquipmentType> _ticked = {...?widget.multi};
  String _query = '';

  bool get _isMulti => widget.multi != null;

  @override
  void initState() {
    super.initState();
    // Opening on the current type: a battery sits near the end of the list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedRow.currentContext;
      if (row != null && row.mounted) {
        Scrollable.ensureVisible(row, alignment: 0.3);
      }
    });
  }

  void _pick(EquipmentType? type) =>
      Navigator.of(context).pop(EquipmentTypeChoice(type));

  void _toggle(EquipmentType type) => setState(() {
    _ticked = _ticked.contains(type)
        ? ({..._ticked}..remove(type))
        : {..._ticked, type};
  });

  List<EquipmentType> _matches(AppLocalizations l10n) => [
    for (final type in searchEquipmentTypes(
      _query,
      label: (t) => t.localizedName(l10n),
      englishLabel: (t) => t.localizedName(_english),
    ))
      if (!widget.hidden.contains(type)) type,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final searching = _query.trim().isNotEmpty;
    final matches = searching ? _matches(l10n) : const <EquipmentType>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            Spacing.s24,
            widget.asSheet ? 0 : Spacing.s24,
            Spacing.s24,
            Spacing.s16,
          ),
          child: Text(
            widget.title,
            style: widget.asSheet
                ? theme.textTheme.titleMedium
                : theme.textTheme.headlineSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: TextField(
            key: const ValueKey('equipment-type-picker-search'),
            autofocus: widget.autofocusSearch,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l10n.equipment_typePicker_searchHint,
            ),
            onChanged: (value) => setState(() => _query = value),
            // Searched afresh: Enter can arrive before the frame that
            // would have rebuilt the list for the last keystroke.
            onSubmitted: (value) {
              if (_isMulti) return;
              _query = value;
              final hits = _matches(l10n);
              if (hits.isNotEmpty) _pick(hits.first);
            },
          ),
        ),
        const SizedBox(height: Spacing.s8),
        Expanded(
          child: searching
              ? _results(context, matches)
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _browseRows(context),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s16,
            Spacing.s16,
          ),
          child: OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: Spacing.s8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.common_action_cancel),
              ),
              if (_isMulti)
                FilledButton(
                  key: const ValueKey('equipment-type-picker-done'),
                  onPressed: () => Navigator.of(context).pop(_ticked),
                  child: Text(l10n.common_action_done),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _browseRows(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return [
      if (widget.noneLabel != null && !_isMulti)
        _single(
          key: const ValueKey('equipment-type-picker-none'),
          title: widget.noneLabel!,
          subtitle: null,
          selected: widget.selected == null,
          onTap: () => _pick(null),
        ),
      for (final group in EquipmentTypeGroup.values)
        if (typesInGroup(group).any((t) => !widget.hidden.contains(t))) ...[
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                Spacing.s16,
                Spacing.s16,
                Spacing.s16,
                Spacing.s4,
              ),
              child: Text(
                group.localizedName(l10n),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          for (final type in typesInGroup(group).sortedByLocalizedName(l10n))
            if (!widget.hidden.contains(type))
              _typeRow(context, type, withGroup: false),
        ],
    ];
  }

  Widget _results(BuildContext context, List<EquipmentType> matches) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (matches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.equipment_typePicker_noMatches,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (widget.onSuggest != null) ...[
                const SizedBox(height: Spacing.s8),
                TextButton.icon(
                  key: const ValueKey('equipment-type-picker-suggest'),
                  icon: const Icon(Icons.lightbulb_outline, size: 18),
                  label: Text(l10n.equipment_suggest_link),
                  onPressed: () {
                    final suggest = widget.onSuggest!;
                    // Ticks made so far are kept, as on Done.
                    Navigator.of(context).pop(_isMulti ? _ticked : null);
                    suggest(_query.trim());
                  },
                ),
              ],
            ],
          ),
        ),
      );
    }
    return ListView(
      children: [
        for (final type in matches) _typeRow(context, type, withGroup: true),
      ],
    );
  }

  Widget _typeRow(
    BuildContext context,
    EquipmentType type, {
    required bool withGroup,
  }) {
    final l10n = context.l10n;
    final key = ValueKey('equipment-type-picker-${type.name}');
    final title = type.localizedName(l10n);
    final subtitle = withGroup ? type.group.localizedName(l10n) : null;
    if (_isMulti) {
      final ticked = _ticked.contains(type);
      final scheme = Theme.of(context).colorScheme;
      // The fill's own foreground, as on a single pick's selected row.
      return ListTileTheme.merge(
        selectedColor: scheme.onSecondaryContainer,
        child: CheckboxListTile(
          key: key,
          value: ticked,
          selected: ticked,
          selectedTileColor: scheme.secondaryContainer,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          onChanged: (_) => _toggle(type),
        ),
      );
    }
    final selected = type == widget.selected;
    final row = _single(
      key: key,
      title: title,
      subtitle: subtitle,
      selected: selected,
      onTap: () => _pick(type),
    );
    return selected && !withGroup
        ? KeyedSubtree(key: _selectedRow, child: row)
        : row;
  }

  /// A row of the single picker: a selected row is filled and checked.
  Widget _single({
    required Key key,
    required String title,
    required String? subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: key,
      selected: selected,
      selectedTileColor: scheme.secondaryContainer,
      selectedColor: scheme.onSecondaryContainer,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: selected ? const Icon(Icons.check) : null,
      onTap: onTap,
    );
  }
}
