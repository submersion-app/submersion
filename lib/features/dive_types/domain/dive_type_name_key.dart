import 'package:submersion/core/text/compose_marks.dart';

const _prefix = 'type-';
final _key = RegExp(r'^type(-\d{1,7})+$');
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
