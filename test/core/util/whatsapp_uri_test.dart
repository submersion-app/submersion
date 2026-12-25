import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/util/whatsapp_uri.dart';

/// The chat a stored WhatsApp number or link opens (issue #5660).
void main() {
  const chat = 'https://wa.me/6281234567890';
  final leftToRight = String.fromCharCode(0x202a);
  final noBreakSpace = String.fromCharCode(0xa0);
  final endOfMark = String.fromCharCode(0x202c);

  // "Office" in Russian: letters outside a to z end a number too.
  final office = String.fromCharCodes([0x43e, 0x444, 0x438, 0x441]);

  group('opens', () {
    for (final (text, link) in [
      ('+62 812-3456-7890', chat),
      ('0062 812 3456 7890', chat),
      ('(+62) 812 3456 7890', chat),
      ('+62 812 3456 7890 (bookings)', chat),
      ('+49 (0) 171 1234567', 'https://wa.me/491711234567'),
      // What follows the number is a note, not more digits.
      ('+62 812 3456 7890 (WA)', chat),
      ('+62 812 3456 7890 WA', chat),
      ('WA: +62 812 3456 7890', chat),
      ('+62 812 3456 7890 $office 12', chat),
      ('+62 812 3456 7890 (office 2)', chat),
      ('+1 (305) 555-0188', 'https://wa.me/13055550188'),
      ('+55 11 91234 - 5678', 'https://wa.me/5511912345678'),
      ('+62 8123-4567-8901', 'https://wa.me/62812345678901'),
      // A slash after an area code belongs to the number.
      ('+49 171/1234567', 'https://wa.me/491711234567'),
      ('+49 33203/123456', 'https://wa.me/4933203123456'),
      // As copied from a contact card or a web page.
      ('$leftToRight+62 812${noBreakSpace}3456 7890$endOfMark', chat),
      (chat, chat),
      ('http://wa.me/6281234567890', chat),
      ('  WA.me/6281234567890 ', chat),
      ('wa.me/message/ABCDEF123', 'https://wa.me/message/ABCDEF123'),
      (
        'https://api.whatsapp.com/send?phone=6281234567890',
        'https://api.whatsapp.com/send?phone=6281234567890',
      ),
      ('whatsapp.com/channel/abc', 'https://whatsapp.com/channel/abc'),
    ]) {
      test('"$text"', () => expect(whatsAppUri(text)?.toString(), link));
    }
  });

  group('opens nothing', () {
    for (final (why, text) in [
      ('no country code', '0812 3456 7890'),
      ('no plus, so the first digits may not be a country', '6281234567890'),
      ('no country code starts with 0', '+0812 3456 7890'),
      ('too short', '+62 81'),
      ('two numbers', '+62 812 3456 7890 / +62 813 3456 7890'),
      ('two short numbers', '+65 612345, 612346'),
      ('two numbers sharing a start', '+65 6123 4567 / 4568'),
      ('two numbers with an ampersand', '+1 305 555 0188 & 0190'),
      ('two numbers with a bar', '+1 305 555 0188 | 0190'),
      ('a range of numbers', '+1 305 555 0188 - 0190'),
      ('a number and its hours', '+1 305 555 0188 (24/7)'),
      ('a note with digits first', '+1 305 555 0188 (24h)'),
      ('a note with digits first, bare', '+62 812 3456 7890 2nd floor'),
      ('a digit in parentheses', '+1 305 555 0188 (2)'),
      ('blank', '  '),
      ('words', 'ask at the desk'),
      ('a look-alike host', 'https://wa.me.example.com/6281234567890'),
      ('another host', 'https://evil.example/wa.me/6281234567890'),
      ('a host that only ends alike', 'https://notwa.me/6281234567890'),
      ('a user before the host', 'https://wa.me@evil.example/6281234567890'),
      ('a user before WhatsApp', 'https://x:y@wa.me/6281234567890'),
    ]) {
      test('$why: "$text"', () => expect(whatsAppUri(text), isNull));
    }
  });
}
