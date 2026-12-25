import 'package:submersion/core/util/phone_uri.dart';

/// The chat [text] opens on WhatsApp, or null when it names none.
///
/// [text] is what a diver typed or a place lists: a WhatsApp link, or a
/// number with its country code. WhatsApp takes the full international
/// number and nothing else, so one without its country code (`0812...`)
/// opens nothing rather than a chat with whoever has the number a guess
/// would give. Two numbers in one text are not run together either.
Uri? whatsAppUri(String text) => _whatsAppLink(text) ?? _chatWith(text);

/// [text] as a link to WhatsApp's own site, always over https.
Uri? _whatsAppLink(String text) {
  final address = text.trim().replaceFirst(_scheme, '');
  final uri = Uri.tryParse('https://$address');
  if (uri == null || uri.userInfo.isNotEmpty || uri.hasPort) return null;
  final ours = _hosts.any((h) => uri.host == h || uri.host.endsWith('.$h'));
  return ours ? uri : null;
}

Uri? _chatWith(String text) {
  final number = text.replaceFirst(_note, '');
  if (_secondNumber.hasMatch(number)) return null;
  final path = phoneUri(number).path;
  final digits = path.startsWith('+')
      ? path.substring(1)
      : path.startsWith('00')
      ? path.substring(2)
      : '';
  return _international.hasMatch(digits) ? Uri.https('wa.me', digits) : null;
}

const _hosts = ['wa.me', 'whatsapp.com'];

final RegExp _scheme = RegExp(r'^https?://', caseSensitive: false);

/// What follows a number from its first letter on, in any script: "(WA)" is
/// a note here, not the keypad digits a vanity number's capitals dial.
final RegExp _note = RegExp(
  r'(?<=\d\P{L}*)\p{L}.*',
  unicode: true,
  dotAll: true,
);

/// A number after another. A slash counts only after a whole number, since
/// some countries write one after the area code (`+49 171/1234567`).
final RegExp _secondNumber = RegExp(
  r'\d\D*[+,;&\n]\D*\d|(?:\d[^\d/]*){8,}/\D*\d',
);

/// A country code and number, 15 digits at most (E.164). No country code
/// starts with 0.
final RegExp _international = RegExp(r'^[1-9]\d{6,14}$');
