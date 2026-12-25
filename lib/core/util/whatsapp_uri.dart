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
  if (_secondNumber.hasMatch(text)) return null;
  final path = phoneUri(text).path;
  final digits = path.startsWith('+')
      ? path.substring(1)
      : path.startsWith('00')
      ? path.substring(2)
      : '';
  return _international.hasMatch(digits) ? Uri.https('wa.me', digits) : null;
}

const _hosts = ['wa.me', 'whatsapp.com'];

final RegExp _scheme = RegExp(r'^https?://', caseSensitive: false);

/// A number after another: a slash is left out, since some countries write
/// one inside a number.
final RegExp _secondNumber = RegExp(r'\d[^\d]*[+,;\n][^\d]*\d');

/// A country code and number, 15 digits at most (E.164). No country code
/// starts with 0.
final RegExp _international = RegExp(r'^[1-9]\d{6,14}$');
