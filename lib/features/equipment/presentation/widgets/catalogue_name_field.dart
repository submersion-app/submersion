import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_typo.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/shared/widgets/forms/autocomplete_options_list.dart';

/// How many names the brand and model fields suggest at once.
const int kCatalogueSuggestionLimit = 8;

/// The names a field suggests. [areGuesses] when none contains what is
/// typed and each is only close to it, or when their maker is itself only
/// close to the brand (issue #5770), so what is typed may well be right as
/// it stands.
typedef CatalogueSuggestions = ({List<String> names, bool areGuesses});

/// [names] that match [typed]: those starting with it first, then those
/// containing it, without case, spaces or punctuation, each name once and
/// none equal to what is typed. Nothing for a blank field.
List<String> _matching(Iterable<String> names, String typed) {
  final query = catalogueNameKey(typed);
  if (query.isEmpty) return const [];
  final seen = <String>{query};
  final starts = <String>[];
  final contains = <String>[];
  for (final name in names) {
    final key = catalogueNameKey(name);
    if (!key.contains(query) || !seen.add(key)) continue;
    (key.startsWith(query) ? starts : contains).add(name);
  }
  return [...starts, ...contains];
}

/// The names in [spellings] that [typed] is close to (issue #5770), each
/// keyed by the name offered and holding every spelling it goes by: the
/// fewest edits first, then by name, and none equal to what is typed.
///
/// With [asOneWord], [typed] is compared without its spaces as well, as
/// [catalogueClosestMaker] compares a maker: "Aqua Lng" finds Aqua Lung.
List<String> _closest(
  Map<String, Iterable<String>> spellings,
  String typed, {
  bool asOneWord = false,
}) {
  final query = catalogueNameKey(typed);
  int? editsTo(Iterable<String> names) => [
    ?catalogueTypedEdits(typed, names),
    if (asOneWord) ?catalogueTypedEdits(query, names),
  ].minOrNull;
  final edits = <String, int>{
    for (final MapEntry(key: name, value: names) in spellings.entries)
      if (catalogueNameKey(name) != query) name: ?editsTo(names),
  };
  return edits.keys.toList()..sort((a, b) {
    final byEdits = edits[a]!.compareTo(edits[b]!);
    return byEdits != 0 ? byEdits : compareTextForSort(a, b);
  });
}

/// Brand names for the brand field of an item of [type]: the diver's own
/// brands ([diverBrands], their spelling) first, then the makers the
/// [catalogue] has a [type] record of, found by their own name or any other
/// name they go by and offered by their own spelling (issue #5118). When
/// none contains what is typed, the names it is a typo of (issue #5770).
CatalogueSuggestions brandSuggestions(
  EquipmentCatalogue catalogue,
  EquipmentType type,
  Iterable<String> diverBrands,
  String typed,
) {
  final query = catalogueNameKey(typed);
  if (query.isEmpty) return (names: const [], areGuesses: false);
  final mine = _matching(diverBrands, typed);
  final taken = {query, ...mine.map(catalogueNameKey)};
  final starts = <String>[];
  final contains = <String>[];
  final makers = catalogue.manufacturerKeys(type);
  for (final name in makers.keys.toList()..sort(compareTextForSort)) {
    final keys = makers[name]!;
    if (keys.any(taken.contains) || !keys.any((k) => k.contains(query))) {
      continue;
    }
    (keys.any((k) => k.startsWith(query)) ? starts : contains).add(name);
  }
  final found = [...mine, ...starts, ...contains];
  if (found.isNotEmpty || catalogue.namesMaker(typed)) {
    return (names: found, areGuesses: false);
  }
  final spellings = <String, Iterable<String>>{};
  final offered = <String>{};
  for (final (name, names) in [
    for (final name in diverBrands) (name, [name]),
    for (final MapEntry(key: name, value: keys) in makers.entries)
      (name, [name, ...keys]),
  ]) {
    if (offered.add(catalogueNameKey(name))) spellings[name] = names;
  }
  return (names: _closest(spellings, typed, asOneWord: true), areGuesses: true);
}

/// Model names for the model field: the [catalogue]'s [type] models of the
/// maker in [brand], or of the one it is a typo of. Nothing until a brand is
/// typed: model names alone are too short to search usefully. When none
/// contains what is typed, the models it is a typo of (issue #5770).
CatalogueSuggestions modelSuggestions(
  EquipmentCatalogue catalogue,
  EquipmentType type,
  String brand,
  String typed,
) {
  final guessed = catalogueClosestMaker(catalogue, type, brand);
  final maker = guessed ?? brand;
  final models = catalogue.models(type, maker);
  final found = _matching(models.map((r) => r.model), typed);
  if (found.isNotEmpty || catalogue.resolve(type, maker, typed) != null) {
    return (names: found, areGuesses: guessed != null);
  }
  final spellings = {
    for (final record in models)
      record.model: [record.model, ...record.aliases],
  };
  return (names: _closest(spellings, typed), areGuesses: true);
}

/// A gear editor text field that suggests names as the diver types
/// (issue #5118). Picking one sets the field to that spelling and nothing
/// else; the field stays free text.
class CatalogueNameField extends StatefulWidget {
  const CatalogueNameField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    required this.suggestionsFor,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;

  /// The names to offer for what is typed now.
  final CatalogueSuggestions Function(String typed) suggestionsFor;

  @override
  State<CatalogueNameField> createState() => _CatalogueNameFieldState();
}

class _CatalogueNameFieldState extends State<CatalogueNameField> {
  // RawAutocomplete takes a controller and a focus node together; this
  // field owns the node and never disposes the caller's controller.
  final _focusNode = FocusNode();

  /// Whether the list only guesses at what is typed, and whether the diver
  /// has moved through it since. Enter takes the highlighted name, and the
  /// first is highlighted from the start: a guess must not overwrite a name
  /// the catalogue lacks (issue #5770) until the diver reaches for it.
  bool _areGuesses = false;
  bool _movedHighlight = false;

  /// The text the list on screen is for. [RawAutocomplete] asks for options
  /// on a caret move too, and then keeps the ones it has, so the flags above
  /// change only with the text.
  String? _listedFor;

  /// The keys [RawAutocomplete] moves its highlight with. Any other
  /// modifier leaves the list alone: Shift with an arrow selects text.
  static List<SingleActivator> get _highlightKeys {
    final isApple = switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    return [
      for (final key in [
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
      ]) ...[
        SingleActivator(key),
        SingleActivator(key, meta: isApple, control: !isApple),
      ],
      const SingleActivator(LogicalKeyboardKey.pageUp),
      const SingleActivator(LogicalKeyboardKey.pageDown),
    ];
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Iterable<String> _optionsFor(String typed) {
    final suggestions = widget.suggestionsFor(typed);
    if (typed != _listedFor) {
      _listedFor = typed;
      _areGuesses = suggestions.areGuesses;
      _movedHighlight = false;
    }
    return suggestions.names.take(kCatalogueSuggestionLimit);
  }

  /// Only listens: the key still reaches the autocomplete.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (_highlightKeys.any((keys) => keys.accepts(event, keyboard))) {
      _movedHighlight = true;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focusNode,
      optionsBuilder: (value) => _optionsFor(value.text),
      // A pick changes the text without asking for options.
      onSelected: (picked) => _listedFor = picked,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onKeyEvent: _onKey,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: InputDecoration(
                labelText: widget.label,
                prefixIcon: Icon(widget.icon),
              ),
              onSubmitted: (_) {
                if (!_areGuesses || _movedHighlight) onFieldSubmitted();
              },
            ),
          ),
      optionsViewBuilder: (context, onSelected, options) =>
          AutocompleteOptionsList<String>(
            options: options,
            onSelected: onSelected,
            labelFor: (option) => option,
          ),
    );
  }
}
