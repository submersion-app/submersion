import 'package:submersion/core/text/ascii_digits.dart';
import 'package:submersion/core/util/phone_uri.dart';

/// The chat [text] opens on WhatsApp, or null when it names none.
///
/// [text] is what a diver typed or a place lists: a WhatsApp link, or a
/// number with its country code, either with a note around it. WhatsApp
/// takes the full international number and nothing else, so one without its
/// country code (`0812...`) opens nothing rather than a chat with whoever
/// has the number a guess would give. Digits that may belong to a second
/// number or a note open nothing either, rather than being run on to the
/// first number.
Uri? whatsAppUri(String text) {
  final plain = asciiDigits(
    text,
  ).replaceAll(_fullWidthPlus, '+').replaceAll(_invisible, '');
  return _whatsAppLink(plain) ?? _chatWith(plain);
}

/// The first link to WhatsApp's own site in [text], always over https.
Uri? _whatsAppLink(String text) {
  final link = _link.firstMatch(text);
  if (link == null) return null;
  final host = link[1]!.toLowerCase();
  final path = link[2]!.replaceFirst(_closingMarks, '');
  if (host != 'wa.me' || !path.startsWith(RegExp(r'/[+\d]'))) {
    return Uri.tryParse('https://$host$path');
  }
  // A number, which may be written with spaces or have a note after it.
  final rest = text.substring(link.end - link[2]!.length + 1);
  final number = rest.split(RegExp('[?#]')).first;
  final chat =
      _chatWith(_international(number)) ??
      _chatWith(_international(_unbroken.stringMatch(number) ?? ''));
  final query = path.indexOf(RegExp('[?#]'));
  if (chat == null || query < 0) return chat;
  return Uri.tryParse('$chat${path.substring(query)}');
}

/// A link's [number] with its plus: it always starts with a country code.
String _international(String number) =>
    number.startsWith(RegExp(r'\+|00')) ? number : '+$number';

Uri? _chatWith(String text) {
  final note = text.indexOf(_note);
  final number = note < 0 ? text : text.substring(0, note);
  if (note >= 0 && _noteDigits.hasMatch(number)) return null;
  if (_secondNumber.hasMatch(number)) return null;
  final path = phoneUri(number).path;
  final digits = path.startsWith('+')
      ? path.substring(1)
      : path.startsWith('00') && !_asianPrefix.hasMatch(number)
      ? path.substring(2)
      : '';
  final full = _withoutTrunkZero(digits);
  return _complete.hasMatch(full) ? Uri.https('wa.me', full) : null;
}

/// [digits] without a zero straight after the country code, which is dialled
/// only inside the country: `+62 0812...` is 62812...
String _withoutTrunkZero(String digits) {
  final code = _countryCode.stringMatch(digits);
  if (code == null || _keepsZero.contains(code)) return digits;
  return digits.replaceFirst('${code}0', code);
}

/// Countries whose numbers keep that zero abroad, or may: Italy (landlines),
/// Ivory Coast, Benin, Gabon, Congo, San Marino and the Vatican. A number
/// there is left as written.
const _keepsZero = {'39', '225', '229', '241', '242', '378', '379'};

/// The country code a number starts with (ITU E.164): one, two or three
/// digits.
final RegExp _countryCode = RegExp(
  r'^(?:1|7|2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58]|\d{3})',
);

/// A country code and number, 15 digits at most (E.164). No country code
/// starts with 0, and country code 1 has ten digits after it, neither the
/// first nor the fourth of them 0 or 1. That also tells `0011`, the
/// international prefix from Australia, from `00` and country code 1.
final RegExp _complete = RegExp(r'^(?:1[2-9]\d{2}[2-9]\d{6}|[2-9]\d{6,14})$');

/// `001`, the international prefix from much of Asia, before a country code
/// of its own: `001 65 9234 5678` is in Singapore. After country code 1
/// comes a group of three.
final RegExp _asianPrefix = RegExp(r'^\D*001\D+\d{1,2}\D');

/// A link to WhatsApp's site: the host, and what follows it. The host stands
/// alone, not as part of another host, a path or a user name.
final RegExp _link = RegExp(
  r'(?<![\w.@/\\-])(?:https?://)?'
  r'((?:[a-z0-9-]+\.)*(?:wa\.me|whatsapp\.com))([/?#][!-~]+)',
  caseSensitive: false,
);

/// Marks after a link that belong to the text around it.
final RegExp _closingMarks = RegExp(r'''[.,;:!)\]}>'"]+$''');

/// A link's number up to its first space, unless more digits follow.
final RegExp _unbroken = RegExp(r'^\+?\d+(?!\S*\d|\s+\d)');

/// What follows a number from its first letter on, in any script: "(WA)" is
/// a note here, not the keypad digits a vanity number's capitals dial.
final RegExp _note = RegExp(
  r'(?<=\d\P{L}*)\p{L}.*',
  unicode: true,
  dotAll: true,
);

/// Digits before a note that may be the note's: ones that touch it ("2nd
/// floor") and a short group after a longer one ("4567 24 hours").
final RegExp _noteDigits = RegExp(r'\d$|\d{3}\D+\d{1,2}\s*$');

/// More digits after a number that are not part of it: a second number, or a
/// note. A number is written with spaces, dashes, dots, slashes and
/// parentheses, so any other mark ends it. Some of those end it too once
/// enough digits stand before them: a slash (not in `+49 171/1234567`), a
/// parenthesis (`+1 (305) 555 0188`), a full stop and a space, and a dash
/// beside a space (`+55 11 91234 - 5678`).
final RegExp _secondNumber = RegExp(
  r'\d\D*(?:[^\d\s\p{Pd}./()]|[\r\n])\D*\d'
  r'|^\D*(?:\d\D*?){8,}(?:[/()]|\.\s)\D*\d'
  r'|^\D*(?:\d\D*?){10,}(?:\s\p{Pd}|\p{Pd}\s)\D*\d',
  unicode: true,
);

final String _fullWidthPlus = String.fromCharCode(0xff0b);

/// Characters that show nothing, such as the direction marks a number copied
/// from a contact card carries.
final RegExp _invisible = RegExp(r'\p{Cf}', unicode: true);
