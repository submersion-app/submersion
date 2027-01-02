import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/universal_import/data/services/macdive_value_mapper.dart';

/// An exposure suit read from free text: its type, and the thickness
/// designation when the text states exactly one (wetsuits only).
typedef SuitClassification = ({EquipmentType type, String? thickness});

/// Classifies a suit as written in an imported log's suit field (issue
/// #1824), so an imported suit can reach the Suit Thickness statistic.
///
/// Returns null when the text does not say which suit it is: the caller then
/// keeps whatever it did before, rather than the classifier guessing. Rules,
/// first match wins:
///
/// 1. A garment worn under or instead of a suit (undersuit, base layer, rash
///    guard, skin suit) is not a suit: null. "Dry undersuit" is a real
///    product and must not read as a drysuit.
/// 2. A semi-dry is a wetsuit (the attribute catalog lists it as a wetsuit
///    style), even though it contains "dry".
/// 3. Text naming both wet and dry is ambiguous: null.
/// 4. The word "dry" or "drysuit", or a membrane or trilaminate suit:
///    drysuit. Neoprene drysuits are sold by thickness, so "dry" beats "mm",
///    and a drysuit records no thickness because the catalog gives it none.
/// 5. The word "wet" or "wetsuit", a shorty, or a thickness token: wetsuit.
///
/// Text that names an accessory (hood, gloves, boots, vest, ...) classifies
/// only through an explicit suit word ("drysuit", "wet suit"): "Dry gloves"
/// and "5mm hood" describe the accessory, not the suit.
///
/// A thickness token is a number with `mm` ("7mm", "6.5 mm") or a slash
/// designation ("5/4", "7/5/3mm") whose panels are each above 0 and at most
/// 15 mm and are written thickest first, as suits are labelled; "1/4" is a
/// fraction, not a suit. A bare number is not one: in "Bare 5" it could be a
/// size or a model. The thickness is recorded only when the text holds
/// exactly one token and names no accessory, because in "Wetsuit, 5mm hood"
/// the 5 mm is the hood's.
SuitClassification? classifySuit(String? text) {
  final s = text?.trim().toLowerCase();
  if (s == null || s.isEmpty) return null;

  if (_notASuit.hasMatch(s)) return null;

  // Shorts named alone are not a suit (#5548), even when named for the suit
  // they go over ("Drysuit shorts", "Wetsuit shorts 1.5mm"): the layer
  // reader then gives them their own type. Joined to a suit ("5mm wetsuit +
  // shorts") the text lists two items, and the suit is what it records.
  if (MacDiveValueMapper.shortsGarment.hasMatch(s) &&
      !_joinsItems.hasMatch(s)) {
    return null;
  }

  // Every vest alias counts (#3108), not only the English word in
  // [_accessory]: "7mm core warmer" and "7mm Eisweste" name the vest. Shorts
  // (#5548) too: "1.5mm neoprene shorts" names the shorts, not a wetsuit.
  final hasAccessory = _namesAccessory(s);
  final thickness = hasAccessory ? null : _singleThickness(s);

  if (_semiDry.hasMatch(s)) {
    return (type: EquipmentType.wetsuit, thickness: thickness);
  }

  final saysDry = hasAccessory
      ? _drysuitWord.hasMatch(s)
      : _dryWord.hasMatch(s) || _drysuitStyle.hasMatch(s);
  final saysWet = hasAccessory
      ? _wetsuitWord.hasMatch(s)
      : _wetWord.hasMatch(s) || _wetsuitStyle.hasMatch(s);
  if (saysDry && saysWet) return null;
  if (saysDry) return (type: EquipmentType.drysuit, thickness: null);
  // A token alone names a wetsuit only here, after nothing said dry, and it
  // is already null when an accessory is named.
  if (saysWet || thickness != null) {
    return (type: EquipmentType.wetsuit, thickness: thickness);
  }
  return null;
}

/// Layers a suit name may claim through the free-text mapper. The field is
/// known to hold a suit, so any other reading of the mapper (it sees fins in
/// the "fin" of "Definition") is not trusted here.
const Set<EquipmentType> _layerTypes = {
  EquipmentType.undersuit,
  EquipmentType.baselayer,
  EquipmentType.rashGuard,
  // A vest (#3108) worn with the suit, when the field names only the vest.
  EquipmentType.vest,
  // Shorts (#5548), likewise.
  EquipmentType.shorts,
};

/// The gear type an imported suit field names, or null when it names none.
///
/// A wetsuit or drysuit comes from [classifySuit], with its thickness; a
/// layer that names itself (undersuit, base layer, rash guard, vest,
/// shorts) takes that type from the free-text mapper (#1885). The CSV and
/// Subsurface XML importers share this rule; what each does with a null
/// differs (#633).
SuitClassification? classifySuitGear(String? text) {
  final classified = classifySuit(text);
  if (classified != null) return classified;
  final mapped = MacDiveValueMapper.equipmentType(text?.trim());
  if (mapped == null || !_layerTypes.contains(mapped)) return null;
  return (type: mapped, thickness: layerThickness(mapped, text));
}

/// The thickness a layer's name states, for the layers sold by thickness:
/// the vest (#3108) and shorts (#5548). Null for any other type.
String? layerThickness(EquipmentType type, String? text) => switch (type) {
  EquipmentType.vest => vestThickness(text),
  EquipmentType.shorts => shortsThickness(text),
  _ => null,
};

/// The thickness a vest's name states (#3108), read the way a wetsuit's is:
/// exactly one token, and none when the text also names another accessory
/// ("Ice vest, 5mm gloves"), whose thickness it could be.
String? vestThickness(String? text) =>
    _garmentThickness(text, MacDiveValueMapper.vestGarment);

/// The thickness the name of a pair of shorts states (#5548), by the vest's
/// rule: "1.5mm neoprene shorts" is 1.5 mm, "Tech shorts, 5mm hood" is none.
String? shortsThickness(String? text) =>
    _garmentThickness(text, MacDiveValueMapper.shortsGarment);

String? _garmentThickness(String? text, RegExp garment) {
  final s = text?.trim().toLowerCase();
  if (s == null || s.isEmpty) return null;
  if (_namesAccessory(s.replaceAll(garment, ' '))) return null;
  return _singleThickness(s);
}

/// Whether [s] names an accessory or a layer worn with the suit, by any of
/// its names.
bool _namesAccessory(String s) =>
    _accessory.hasMatch(s) ||
    MacDiveValueMapper.vestGarment.hasMatch(s) ||
    MacDiveValueMapper.shortsGarment.hasMatch(s);

/// Whether [name] names a suit's accessory or a part of one, and no suit
/// (#6332): "Drysuit gloves" and "Drysuit wrist seals" are typed as the suit
/// whose word they contain, but the diver's suit is another item. "Wetsuit +
/// hood" and "Drysuit with latex seals" list the suit too, so they are not.
bool namesOnlySuitAccessory(String name) {
  bool isAddOn(String s) => _namesAccessory(s) || _suitPart.hasMatch(s);
  final s = name.toLowerCase();
  return isAddOn(s) &&
      !s
          .split(_joinsItems)
          .any((item) => !isAddOn(item) && classifySuit(item) != null);
}

/// What a suit is repaired, fitted or looked after with. "Zip" is left out:
/// it describes a suit ("Front zip wetsuit").
final RegExp _suitPart = RegExp(
  r'\b(?:seals?|zippers?|valves?|cuffs?|rings?|o-rings?|hoses?|inflators?'
  r'|suspenders|braces|collars?|gaiters?|liners?|hangers?|repairs?|patch(?:es)?'
  r'|kits?|wax|lube|lubricant|glue|cement|cleaner|shampoo|spares?|parts?'
  r'|replacements?)\b',
);

final RegExp _notASuit = RegExp(
  r'under\s?suit|under\s?garment|base[\s-]?layer|rash[\s-]?guard|skin\s?suit',
);

/// Whole words only, forms spelled out: "hooded" describes a suit ("7mm
/// hooded wetsuit"), while "hoodie" and "booties" are accessories.
final RegExp _accessory = RegExp(
  r'\b(?:hoods?|hoodies?|gloves?|boots?|booties?|mitts?|mittens?|socks?'
  r'|vests?|jackets?)\b',
);
final RegExp _semiDry = RegExp(r'\bsemi[\s-]?dry');
final RegExp _dryWord = RegExp(r'\bdry(?:[\s-]?suits?)?\b');
final RegExp _wetWord = RegExp(r'\bwet(?:[\s-]?suits?)?\b');
final RegExp _drysuitWord = RegExp(r'\bdry[\s-]?suits?\b');
final RegExp _wetsuitWord = RegExp(r'\bwet[\s-]?suits?\b');
final RegExp _drysuitStyle = RegExp(r'\b(?:membrane|trilam)');
// A shorty and a short john (#5548) are wetsuit styles, never shorts.
final RegExp _wetsuitStyle = RegExp(r'\bshort(?:y|ie|[\s-]*johns?\b)');

/// A word or sign that joins two items in one name ("wetsuit + shorts",
/// "suit, hood", "suit with shorts"). A slash is left out: it joins the
/// panels of a thickness designation ("5/4").
final RegExp _joinsItems = RegExp(r'[+&,]|\b(?:and|with|und|mit)\b|\bw/');

const String _panel = r'\d+(?:\.\d+)?';

/// A slash designation ("5/4", "5mm/4mm", "7/5/3mm") or a single panel with
/// `mm`. The guards keep a token from starting or ending inside a longer
/// number or word: a hyphen or slash beside it means it is only part of a
/// designation ("5-4mm"), and a comma or period only joins digits, as a
/// decimal. "6,5mm" is therefore none and "5/4,5" is not cut to "5/4", while
/// "7mm, 3mm" and "7mm,3mm" are two tokens: nothing numeric continues past
/// "mm".
final RegExp _thicknessToken = RegExp(
  '(?<![\\w/\\-]|\\d[.,])'
  '(?:$_panel(?:\\s*mm)?(?:\\s*/\\s*$_panel(?:\\s*mm)?)+|$_panel\\s*mm)'
  '(?![\\w/\\-])(?!(?<=\\d)[.,]\\d)',
);
final RegExp _panelNumber = RegExp(_panel);

/// The one thickness token in [s], or null when there is none, more than one
/// distinct token, or a token whose panels are outside (0, 15] mm or not
/// written thickest first.
String? _singleThickness(String s) {
  final tokens = {for (final m in _thicknessToken.allMatches(s)) m.group(0)!};
  if (tokens.length != 1) return null;
  final token = tokens.single;
  final panels = [
    for (final m in _panelNumber.allMatches(token)) double.parse(m.group(0)!),
  ];
  final inRange = panels.every((mm) => mm > 0 && mm <= 15);
  final thickestFirst = [
    for (var i = 1; i < panels.length; i++) panels[i] <= panels[i - 1],
  ].every((ok) => ok);
  return inRange && thickestFirst ? token : null;
}
