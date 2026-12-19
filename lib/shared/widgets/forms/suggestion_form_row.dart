import 'package:flutter/material.dart';

import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/forms/autocomplete_options_list.dart';
import 'package:submersion/shared/widgets/forms/blank_row_placeholder.dart';
import 'package:submersion/shared/widgets/forms/form_field_semantics.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';
import 'package:submersion/shared/widgets/forms/suggestion_matching.dart';
import 'package:submersion/shared/widgets/markdown_notes/markdown_notes_field.dart';

/// Row-styled autocomplete text field: label left, always-mounted bare
/// field right (safe for validators inside always-open sections), with a
/// dropdown that offers substring matches first, then fuzzy near-matches
/// when [enableFuzzy].
///
/// [caption] renders muted under the row (merge source label);
/// [trailing] docks a widget after the field (merge cycle button).
/// With an empty [suggestions] list this is simply a merge-capable text
/// row — the overlay never appears.
class SuggestionFormRow extends StatefulWidget {
  const SuggestionFormRow({
    super.key,
    required this.label,
    required this.controller,
    required this.suggestions,
    this.validator,
    this.enableFuzzy = false,
    this.textCapitalization = TextCapitalization.none,
    this.placeholder,
    this.maxLines = 1,
    this.caption,
    this.trailing,
    this.markdown = false,
    this.autofocus = false,
    this.keyboardType,
  }) : assert(
         !markdown || suggestions.length == 0,
         'A Markdown notes row offers no suggestions',
       );

  final String label;
  final TextEditingController controller;
  final List<String> suggestions;
  final String? Function(String?)? validator;
  final bool enableFuzzy;
  final TextCapitalization textCapitalization;
  final String? placeholder;
  final int maxLines;
  final String? caption;
  final Widget? trailing;

  /// A Markdown notes row (#3683): the label and [trailing] sit above the
  /// notes editor with its formatting bar, in place of the autocomplete
  /// field.
  final bool markdown;

  /// Whether the field takes the focus as it first appears: where a new
  /// record starts (a new site's name, issue #4527).
  final bool autofocus;

  /// The keyboard to offer; null leaves the text field's default.
  final TextInputType? keyboardType;

  @override
  State<SuggestionFormRow> createState() => _SuggestionFormRowState();
}

class _SuggestionFormRowState extends State<SuggestionFormRow> {
  // RawAutocomplete requires controller and focusNode together; we own the
  // node and must never dispose the external controller.
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    // The default cue gives way to the caret while the field is focused
    // ([blankRowPlaceholder]).
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChange)
      ..dispose();
    super.dispose();
  }

  String? get _hint => blankRowPlaceholder(
    context,
    widget.placeholder,
    focused: _focusNode.hasFocus,
  );

  Iterable<String> _optionsFor(String text) {
    final query = text.trim();
    final substring = suggestionsContaining(widget.suggestions, query);
    if (query.isEmpty || !widget.enableFuzzy) return substring;

    final substringSet = substring.map((s) => s.toLowerCase()).toSet();
    final fuzzy =
        widget.suggestions
            .where((s) => !substringSet.contains(s.toLowerCase()))
            .map((s) => (s, diceCoefficient(query, s)))
            .where((pair) => pair.$2 >= 0.7)
            .toList()
          ..sort((a, b) => b.$2.compareTo(a.$2));
    return [...substring, ...fuzzy.map((pair) => pair.$1)];
  }

  /// The row's label beside its field, which carries the same words.
  Widget _visibleLabel(ThemeData theme) =>
      visibleFormLabel(widget.label, style: theme.textTheme.bodyMedium);

  Widget _caption(ThemeData theme) => Padding(
    padding: const EdgeInsets.only(top: Spacing.s2),
    child: Text(
      widget.caption!,
      style: theme.textTheme.bodySmall!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _markdownRow(ThemeData theme) {
    return Padding(
      padding: FormStyle.rowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _visibleLabel(theme)),
              ?widget.trailing,
            ],
          ),
          const SizedBox(height: Spacing.s4),
          MarkdownNotesField(
            controller: widget.controller,
            focusNode: _focusNode,
            autofocus: widget.autofocus,
            semanticsLabel: widget.label,
            validator: widget.validator,
            maxLines: widget.maxLines,
            textCapitalization: widget.textCapitalization,
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: _hint,
            ),
          ),
          if (widget.caption != null) _caption(theme),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.markdown) return _markdownRow(theme);
    return Padding(
      padding: FormStyle.rowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: widget.maxLines > 1
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              _visibleLabel(theme),
              const SizedBox(width: Spacing.s12),
              Expanded(
                child: RawAutocomplete<String>(
                  textEditingController: widget.controller,
                  focusNode: _focusNode,
                  optionsBuilder: (value) => _optionsFor(value.text),
                  fieldViewBuilder:
                      (context, controller, focusNode, onFieldSubmitted) {
                        return namedFormField(
                          widget.label,
                          TextFormField(
                            controller: controller,
                            focusNode: focusNode,
                            autofocus: widget.autofocus,
                            validator: widget.validator,
                            textCapitalization: widget.textCapitalization,
                            keyboardType: widget.keyboardType,
                            maxLines: widget.maxLines,
                            textAlign: widget.maxLines > 1
                                ? TextAlign.start
                                : TextAlign.end,
                            style: theme.textTheme.bodyMedium,
                            decoration: InputDecoration(
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              focusedErrorBorder: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              hintText: _hint,
                            ),
                            onFieldSubmitted: (_) => onFieldSubmitted(),
                          ),
                        );
                      },
                  optionsViewBuilder: (context, onSelected, options) =>
                      AutocompleteOptionsList<String>(
                        options: options,
                        onSelected: onSelected,
                        labelFor: (option) => option,
                      ),
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: Spacing.s8),
                widget.trailing!,
              ],
            ],
          ),
          if (widget.caption != null) _caption(theme),
        ],
      ),
    );
  }
}
