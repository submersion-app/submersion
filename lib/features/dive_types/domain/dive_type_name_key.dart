import 'package:submersion/core/text/compose_marks.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';

const _prefix = 'type-';
final _key = RegExp(r'^type(-\d{1,7})+$');
final _slugWord = RegExp('[a-z0-9]');
final _space = RegExp(r'\s+');
final _otherScript = RegExp(r'(?!\p{Script=Latin})\p{L}', unicode: true);

/// Whether [name] has a letter of another script than Latin, which a dive
/// type's slug cannot keep.
bool hasNonLatinLetter(String name) => _otherScript.hasMatch(name);

/// An id for an imported dive type whose [name] a slug cannot hold (issue
/// #6232): the numbers of its characters.
///
/// Two names never share one, and it is plain text, since an id with no Latin
/// letter or digit does not survive a UDDF export and import.
String diveTypeNameKey(String name) {
  final spelled = composeMarks(
    name.trim().toLowerCase(),
  ).replaceAll(_space, ' ');
  return '$_prefix${spelled.runes.join('-')}';
}

/// The name [id] was made from by [diveTypeNameKey], in lower case, or null
/// for any other id. A dive keeps such an id when its type was left out of
/// the import, and is still shown with the name.
String? diveTypeNameOfKey(String id) {
  if (!_key.hasMatch(id)) return null;
  final runes = id
      .substring(_prefix.length)
      .split('-')
      .map(int.parse)
      .toList(growable: false);
  if (runes.any((rune) => rune > 0x10FFFF)) return null;
  final name = String.fromCharCodes(runes);
  return hasNonLatinLetter(name) ? name : null;
}

/// The slug of [name], or null when it keeps no letter or digit: two words in
/// another script leave only the underscore between them.
String? readableDiveTypeSlug(String name) {
  final slug = DiveTypeEntity.generateSlug(name);
  return _slugWord.hasMatch(slug) ? slug : null;
}

/// The id an import gives a dive type the file knows only by [name], or null
/// when the name says nothing.
///
/// A slug drops every letter of another script: what is left is at most an
/// abbreviation or a number that several types can share. Such a name is
/// keyed by its characters instead (issue #6232), and the duplicate check,
/// which knows the built-in names and the diver's own types, links it.
String? importedDiveTypeId(String name) => hasNonLatinLetter(name)
    ? diveTypeNameKey(name)
    : readableDiveTypeSlug(composeMarks(name));

/// The other ids a dive type called [name] may have in a library: the slugs
/// imports gave it before [importedDiveTypeId] keyed it by its characters, or
/// before they joined a letter and its accent.
Set<String> formerDiveTypeIds(String name) =>
    {?readableDiveTypeSlug(name), ?readableDiveTypeSlug(foldForSearch(name))}
      ..remove(importedDiveTypeId(name));
