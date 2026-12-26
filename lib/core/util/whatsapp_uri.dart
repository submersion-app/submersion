import 'dart:convert';

import 'package:submersion/core/text/ascii_digits.dart';
import 'package:submersion/core/util/phone_plan.dart';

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
  final plain = _plain(text);
  return _whatsAppLink(plain) ?? _chatWith(plain);
}

/// [text] with the digits and plus of any script as ASCII ones, and without
/// characters that show nothing.
String _plain(String text) => asciiDigits(
  text,
).replaceAll(_fullWidthPlus, '+').replaceAll(_invisible, '');

/// The first link to WhatsApp's own site in [text], always over https.
Uri? _whatsAppLink(String text) {
  final link = _link.firstMatch(text);
  if (link == null) return null;
  final host = link[1]!.toLowerCase();
  final path = link[2]!
      .replaceFirst(_closingMarks, '')
      .replaceFirstMapped(
        _otherScriptPhone,
        (m) => '${m[1]}${Uri.encodeComponent(_decoded(m[2]!))}',
      );
  final opened = Uri.tryParse('https://$host$path');
  // The link ends at the first space, but a number in it may go on.
  final after = text.substring(link.end);
  if (host != 'wa.me') {
    final phone = _phoneParameter.firstMatch(path)?[1];
    if (phone == null || !after.startsWith(_moreDigits)) return opened;
    return _chatWith(
      _international(_decoded('$phone$after'.split(RegExp('[&#]')).first)),
    );
  }
  // Without the slash it starts with.
  final rest = '${link[2]!.substring(1)}$after';
  final number = _decoded(rest.split(RegExp('[?#]')).first);
  if (!number.startsWith(RegExp(r'[+\d]'))) return opened;
  final chat =
      _chatWith(_international(number)) ??
      _chatWith(
        _international(_unbroken.stringMatch(number) ?? ''),
        anyLength: true,
      );
  final query = path.indexOf(RegExp('[?#]'));
  if (chat == null || query < 0) return chat;
  return Uri.tryParse('$chat${path.substring(query)}');
}

/// A link's [text] with its percent escapes read: a browser copies the
/// spaces and the digits of other scripts in a link that way. An escape that
/// means nothing stays a mark.
String _decoded(String text) => _plain(
  text.replaceAllMapped(
    _escapes,
    (m) => utf8.decode([
      for (final hex in m[0]!.substring(1).split('%'))
        int.parse(hex, radix: 16),
    ], allowMalformed: true),
  ),
);

/// A link's [number] with its plus: it always starts with a country code.
String _international(String number) =>
    number.startsWith(RegExp(r'\+|00')) ? number : '+$number';

/// The chat with the number [text] gives. One shorter than its country's
/// numbers is not whole, and a longer one has a note's digits in it, unless
/// [anyLength], for a link that WhatsApp or the business made.
Uri? _chatWith(String text, {bool anyLength = false}) {
  final note = text.indexOf(_note);
  if (note >= 0 && _numberInNote.hasMatch(text.substring(note))) return null;
  final written = note < 0 ? text : text.substring(0, note);
  final prefix = _internationalPrefix.firstMatch(written);
  if (prefix == null) return null;
  final afterPrefix = written.substring(prefix.end);
  final plan = PhonePlan.of(_digitsOf(afterPrefix));
  if (plan == null) return null;
  final number = _withoutTrunkPrefix(afterPrefix, plan);
  if (_secondNumber.hasMatch(number)) return null;
  final digits = _digitsOf(number);
  final length = digits.length - plan.code.length;
  if (note >= 0 && !text.startsWith(_ownName, note)) {
    if (_touchesNote.hasMatch(number)) return null;
    final last = _shortLastGroup.firstMatch(number)?[1];
    // Short of a whole number without it, so the group is not the note's.
    if (last != null && length - last.length >= plan.lengths.$1) return null;
  }
  final (fewest, most) = plan.lengths;
  if (!anyLength && (length < fewest || length > most)) return null;
  return _complete.hasMatch(digits) ? Uri.https('wa.me', digits) : null;
}

String _digitsOf(String text) => text.replaceAll(RegExp(r'\D'), '');

/// [number], which starts with its country code, without the zero (Hungary:
/// 06) that is dialled only inside the country: `+62 0812...` is 62812...
/// Many write it as "(0)", also where it is part of the number.
String _withoutTrunkPrefix(String number, PhonePlan plan) {
  final plain = number.replaceFirst(_bracketedZero, '0');
  if (plan.trunkPrefix.isEmpty) return plain;
  final code = plan.code.split('').join(r'\D*');
  return plain.replaceFirstMapped(
    RegExp('^(\\D*$code\\D*)(?:${plan.trunkPrefix}|0)'),
    (m) => m[1]!,
  );
}

final RegExp _bracketedZero = RegExp(r'\(\s*0\s*\)');

/// What stands before a country code: a plus or 00, not the 0 of a number
/// without one. The digits may be in parentheses, `+(62)`. `001`, the
/// international prefix from much of Asia, is not one when a country code of
/// its own follows: `001 65 9234 5678` is in Singapore. After country code 1
/// comes a group of three.
final RegExp _internationalPrefix = RegExp(
  r'^\D*(?:\+\s*\(?\s*(?=\d)|00(?!1\D+\d{1,2}\D))',
);

/// A country code and number, 15 digits at most (E.164). No country code
/// starts with 0, and country code 1 has ten digits after it, neither the
/// first nor the fourth of them 0 or 1. That also tells `0011`, the
/// international prefix from Australia, from `00` and country code 1.
final RegExp _complete = RegExp(r'^(?:1[2-9]\d{2}[2-9]\d{6}|[2-9]\d{6,14})$');

/// A link to WhatsApp's site: the host, and what follows it. The host stands
/// alone, not as part of another host, a path or a user name.
final RegExp _link = RegExp(
  r'(?<![\w.@/\\-])(?:https?://)?'
  r'((?:[a-z0-9-]+\.)*(?:wa\.me|whatsapp\.com))([/?#][!-~]+)',
  caseSensitive: false,
);

/// The number a send link (`?phone=62812...`) ends with.
final RegExp _phoneParameter = RegExp(r'[?&]phone=([^&#]*)$');

/// A send link's number with escapes beyond ASCII in it.
final RegExp _otherScriptPhone = RegExp(
  r'([?&]phone=)([^&#]*%[89a-f][^&#]*)',
  caseSensitive: false,
);

final RegExp _moreDigits = RegExp(r'\s+[-(.]?\d');

final RegExp _escapes = RegExp('(?:%[0-9a-f]{2})+', caseSensitive: false);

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

/// Another number in a note ("or 0813 3456 7890"): seven digits or more,
/// unless they start with a time (`08.00-17.00`).
final RegExp _numberInNote = RegExp(
  r'(?<![\d.])(?!\d{1,2}\.\d{2}(?!\.?\d))\d(?:[\s\p{Pd}./()]*\d){6,}',
  unicode: true,
);

/// A note that says what the number is for, and has no digits of its own.
final RegExp _ownName = RegExp(
  r'(?:whats\s*app|wa)(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);

/// Digits that touch the note after them, which are the note's: "2nd floor".
final RegExp _touchesNote = RegExp(r'\d$');

/// A short group after a longer one, which may be the note's: "4567 24
/// hours".
final RegExp _shortLastGroup = RegExp(r'\d{3}\D+(\d{1,2})\s*$');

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
