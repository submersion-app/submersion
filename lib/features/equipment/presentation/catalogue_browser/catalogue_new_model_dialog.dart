import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion_url.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_suggestion_preview.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks for a model the catalogue lacks (issue #5301): maker, model and
/// type, started from [initial], the specs from [initial.specLines] each
/// with a tick, a source and a note, and shows what will be public before
/// Open. Null when the diver cancels.
///
/// The preview shows the suggestion as [fit] shortens it to fit its link,
/// then the fields the link adds ([postedContext]).
Future<CatalogueNewModel?> showCatalogueNewModelDialog(
  BuildContext context, {
  required CatalogueNewModel initial,
  CatalogueNewModel Function(CatalogueNewModel model)? fit,
  List<String> Function(CatalogueNewModel model)? postedContext,
}) => showDialog<CatalogueNewModel>(
  context: context,
  builder: (_) =>
      _NewModelDialog(initial: initial, fit: fit, postedContext: postedContext),
);

class _NewModelDialog extends StatefulWidget {
  const _NewModelDialog({required this.initial, this.fit, this.postedContext});

  final CatalogueNewModel initial;
  final CatalogueNewModel Function(CatalogueNewModel model)? fit;
  final List<String> Function(CatalogueNewModel model)? postedContext;

  @override
  State<_NewModelDialog> createState() => _NewModelDialogState();
}

class _NewModelDialogState extends State<_NewModelDialog> {
  late final _maker = TextEditingController(text: widget.initial.maker);
  late final _model = TextEditingController(text: widget.initial.model);
  final _source = TextEditingController();
  final _note = TextEditingController();
  late EquipmentType _type = widget.initial.type;

  /// The specs the diver keeps, by index into the initial lines.
  late Set<int> _kept = {
    for (var i = 0; i < widget.initial.specLines.length; i++) i,
  };
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_maker, _model, _source, _note]) {
      c.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final c in [_maker, _model, _source, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The item's specs belong to its own type: another type's keys differ,
  /// so they are offered only while the type is the item's.
  bool get _specsApply => _type == widget.initial.type;

  CatalogueNewModel get _current => CatalogueNewModel(
    maker: _maker.text.trim(),
    model: _model.text.trim(),
    type: _type,
    specLines: [
      if (_specsApply)
        for (final (i, line) in widget.initial.specLines.indexed)
          if (_kept.contains(i)) line,
    ],
    source: _source.text,
    note: _note.text,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final current = _current;
    // What the link will carry, shortened to fit when it is very long.
    final shown = widget.fit?.call(current) ?? current;
    final makerMissing = current.maker.isEmpty;
    final modelMissing = current.model.isEmpty;

    void open() {
      if (makerMissing || modelMissing) {
        setState(() => _showErrors = true);
        return;
      }
      Navigator.of(context).pop(current);
    }

    return AlertDialog(
      title: Text(l10n.equipment_catalogueSuggest_newModelTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('new-model-maker'),
              controller: _maker,
              maxLength: kSuggestionNameMax,
              decoration: InputDecoration(
                labelText: l10n.equipment_catalogueBrowser_makerLabel,
                errorText: _showErrors && makerMissing
                    ? l10n.equipment_catalogueSuggest_makerRequired
                    : null,
              ),
            ),
            const SizedBox(height: Spacing.s12),
            TextField(
              key: const ValueKey('new-model-model'),
              controller: _model,
              maxLength: kSuggestionNameMax,
              decoration: InputDecoration(
                labelText: l10n.equipment_edit_modelLabel,
                errorText: _showErrors && modelMissing
                    ? l10n.equipment_catalogueSuggest_modelRequired
                    : null,
              ),
            ),
            const SizedBox(height: Spacing.s12),
            DropdownButtonFormField<EquipmentType>(
              key: const ValueKey('new-model-type'),
              initialValue: _type,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.equipment_catalogueBrowser_typeLabel,
              ),
              items: [
                for (final type in EquipmentType.values)
                  DropdownMenuItem(
                    value: type,
                    child: Text(type.localizedName(l10n)),
                  ),
              ],
              onChanged: (type) {
                if (type != null) setState(() => _type = type);
              },
            ),
            if (_specsApply && widget.initial.specLines.isNotEmpty) ...[
              const SizedBox(height: Spacing.s12),
              Text(
                l10n.equipment_catalogueSuggest_specs,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final (i, line) in widget.initial.specLines.indexed)
                CheckboxListTile(
                  key: ValueKey('new-model-spec-$i'),
                  value: _kept.contains(i),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(line),
                  onChanged: (on) => setState(() {
                    _kept = on == true
                        ? {..._kept, i}
                        : ({..._kept}..remove(i));
                  }),
                ),
            ],
            const SizedBox(height: Spacing.s12),
            CatalogueSourceAndNoteFields(source: _source, note: _note),
            const SizedBox(height: Spacing.s16),
            CatalogueSuggestionPreview(
              lines: [
                '${shown.maker} ${shown.model}',
                // As posted: the type's English name and key.
                '${l10n.equipment_catalogueBrowser_typeLabel}: '
                    '${catalogueSuggestionTypeText(shown.type)}',
                ...shown.specLines,
                if (shown.source?.trim().isNotEmpty ?? false)
                  '${l10n.equipment_catalogueSuggest_source}: '
                      '${shown.source!.trim()}',
                if (shown.note?.trim().isNotEmpty ?? false) shown.note!.trim(),
                ...?widget.postedContext?.call(shown),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const ValueKey('suggest-open'),
          onPressed: open,
          child: Text(l10n.equipment_catalogueSuggest_open),
        ),
      ],
    );
  }
}
