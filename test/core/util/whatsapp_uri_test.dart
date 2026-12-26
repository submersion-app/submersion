import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/util/whatsapp_uri.dart';

/// The chat a stored WhatsApp number or link opens (issue #5660).
void main() {
  const site = 'https://wa.me';
  const chat = '$site/6281234567890';
  final leftToRight = String.fromCharCode(0x202a);
  final noBreakSpace = String.fromCharCode(0xa0);
  final endOfMark = String.fromCharCode(0x202c);

  // "Office" in Russian: letters outside a to z end a number too.
  final office = String.fromCharCodes([0x43e, 0x444, 0x438, 0x441]);

  // The digits of [zero]'s script: Arabic, Persian or full-width.
  String digitsFrom(int zero, String text) => text.replaceAllMapped(
    RegExp(r'\d'),
    (m) => String.fromCharCode(zero + int.parse(m[0]!)),
  );
  final fullWidthPlus = String.fromCharCode(0xff0b);
  final bullet = String.fromCharCode(0x2022);
  final arabicComma = String.fromCharCode(0x60c);
  final ideographicComma = String.fromCharCode(0x3001);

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
      // A link with text around it.
      ('wa.me/6281234567890 (office)', chat),
      ('wa.me/6281234567890 (24h)', chat),
      ('Book: https://wa.me/6281234567890', chat),
      ('Book (https://wa.me/message/ABCDEF123).', '$site/message/ABCDEF123'),
      ('wa.me/6281234567890, wa.me/6281234567891', chat),
      ('https://wa.me/6281234567890 / +62 813 3456 7890', chat),
      ('$chat?text=Hi%2024', '$chat?text=Hi%2024'),
      // A link written the way a number is.
      ('wa.me/+62 812 3456 7890', chat),
      ('wa.me/62 812-3456-7890', chat),
      ('wa.me/6281234 567890', chat),
      ('+62 812 3456 7890 (see whatsapp.com)', chat),
      // The zero dialled inside the country is not part of the number.
      ('+62 0812 3456 7890', chat),
      ('+62081234567890', chat),
      ('0062 0812 3456 7890', chat),
      ('+44 07700 900123', 'https://wa.me/447700900123'),
      ('+972 054 123 4567', 'https://wa.me/972541234567'),
      ('wa.me/62081234567890', chat),
      // It is in Italy and in Ivory Coast, among others.
      ('+39 06 1234 5678', 'https://wa.me/390612345678'),
      ('+225 07 12 34 56 78', 'https://wa.me/2250712345678'),
      ('001 305 555 0188', 'https://wa.me/13055550188'),
      ('0013055550188', 'https://wa.me/13055550188'),
      // Other digits, as an Arabic, Persian or Japanese keyboard types them.
      ('+${digitsFrom(0x660, '62 812 3456 7890')}', chat),
      ('+${digitsFrom(0x6f0, '62 812 3456 7890')}', chat),
      (fullWidthPlus + digitsFrom(0xff10, '62 812 3456 7890'), chat),
      // A direction mark inside the number.
      ('+${String.fromCharCode(0x200e)}62 812 3456 7890', chat),
      // Marks that a number is written with, and ones after its end.
      ('+62.812.3456.7890', chat),
      ('+33 6 12 34 56 78 bureau', 'https://wa.me/33612345678'),
      ('+62 812 3456 7890.', chat),
      ('(+62 812 3456 7890)', chat),
      // The country code and a zero may come up again later in the number.
      ('+20 100 200 1234', 'https://wa.me/201002001234'),
      ('+62 812 3620 1234', 'https://wa.me/6281236201234'),
      ('+1 305 510 0188', 'https://wa.me/13055100188'),
      ('+2 0100 123 4567', 'https://wa.me/201001234567'),
      // The zero is part of the number in these countries, "(0)" or not.
      ('+39 (0)565 123456', 'https://wa.me/390565123456'),
      ('+39 (0) 30 1234567', 'https://wa.me/390301234567'),
      ('+225 (0)7 12 34 56 78', 'https://wa.me/2250712345678'),
      ('+226 07 12 34 56', 'https://wa.me/22607123456'),
      ('+992 01 234 5678', 'https://wa.me/992012345678'),
      // Hungary dials 06 inside the country.
      ('+36 06 20 123 4567', 'https://wa.me/36201234567'),
      ('+36 (06) 20 123 4567', 'https://wa.me/36201234567'),
      ('+36 20 123 4567', 'https://wa.me/36201234567'),
      // A plus before a parenthesis.
      ('+(62) 812 3456 7890', chat),
      ('+ (62)812-3456-7890', chat),
      // The zero dialled inside the country is not counted.
      ('+49 (0)33203/123456', 'https://wa.me/4933203123456'),
      ('+49 (038392) 12345', 'https://wa.me/493839212345'),
      ('+880 (01812) 341668', 'https://wa.me/8801812341668'),
      // Numbers that end in a group of three and one of two.
      ('+261 32 12 345 67 WhatsApp', 'https://wa.me/261321234567'),
      ('+421 2 314 347 66 WhatsApp', 'https://wa.me/421231434766'),
      ('+46 70 123 45 67 WhatsApp', 'https://wa.me/46701234567'),
      // Links with spaces in the number, as typed or as a browser copies it.
      ('https://api.whatsapp.com/send?phone=+62 812 3456 7890', chat),
      ('https://api.whatsapp.com/send?phone=62 812-3456-7890&text=Hi', chat),
      ('https://api.whatsapp.com/send?phone=62812345678 90', chat),
      (
        'https://api.whatsapp.com/send?phone=6281234567890 (office)',
        'https://api.whatsapp.com/send?phone=6281234567890',
      ),
      // Digits of another script, as a browser copies them.
      (
        '$site/${Uri.encodeComponent(digitsFrom(0x660, '+62 812 3456 7890'))}',
        chat,
      ),
      (
        'https://api.whatsapp.com/send?phone='
            '${Uri.encodeComponent(digitsFrom(0x660, '6281234567890'))}&text=Hi',
        'https://api.whatsapp.com/send?phone=6281234567890&text=Hi',
      ),
      // Hours in a note are no second number.
      ('+62 812 3456 7890 WA 08.00-17.00', chat),
      ('+62 812 3456 7890 Mon-Sat 08:00 - 17:00', chat),
      ('wa.me/6281234567890 or call 0361 555 0188', chat),
      ('https://wa.me/+62%20812%203456%207890', chat),
      ('wa.me/62812%203456%207890?text=Hi', '$chat?text=Hi'),
      ('https://wa.me/%2B6281234567890', chat),
      // A toll-free number is longer than the others; its link is right.
      ('https://wa.me/9118001234567', 'https://wa.me/9118001234567'),
      ('+359 56 138 32 WhatsApp', 'https://wa.me/3595613832'),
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
      ('a colon', '+62 812 3456 7890 : 24'),
      ('a bullet', '+65 6123 4567 $bullet 4568'),
      ('an Arabic comma', '+65 6123 4567$arabicComma 4568'),
      ('an ideographic comma', '+65 6123 4567${ideographicComma}4568'),
      ('a square bracket', '+65 6123 4567 [2]'),
      ('a number sign', '+65 6123 4567 #2 and 3'),
      ('a new sentence', '+65 6123 4567. 24 hours'),
      ('a second number in parentheses', '(+65 6123 4567) 24'),
      ('a slash after an area code and one after', '+49 (171) 1234567 / 24'),
      ('a dash with one space', '+62 812 3456 789- 24'),
      ('hours with no mark', '+65 6123 4567 24 hours'),
      ('hours after a dash', '+65 6123 4567-24 hours'),
      ('0011, from Australia', '0011 62 812 3456 7890'),
      ('001, from Asia', '001 65 9234 5678'),
      ('001, from Asia, too long', '001 62 812 3456 7890'),
      ('a North American number cut short', '+1 305 555'),
      ('a link with no country code', 'wa.me/0812 3456 7890'),
      ('a link with two numbers', 'wa.me/+65 6123 4567 / 4568'),
      (
        'digits after a complete number in a send link',
        'https://api.whatsapp.com/send?phone=6281234567890 24 hours',
      ),
      (
        'a second number after a word',
        '+62 812 3456 7890 or +62 813 3456 7890',
      ),
      ('a local number after a word', '+62 812 3456 7890 or 0813 3456 7890'),
      ('a dotted number after a word', '+33 6 12 34 56 78 ou 06.12.34.56.79'),
      (
        'a labelled second number',
        '+62 361 555 0188 phone, +62 812 3456 7890 WA',
      ),
      ('fewer digits than the country has', '+65 6123 45'),
      ('hours after a number in pairs', '+33 6 12 34 56 78 24 heures'),
      ('hours after a Swedish number', '+46 70 123 45 67 24 h'),
      ('a digit after a number in pairs', '+47 22 12 34 56 2 etasje'),
      ('hours after a number that could be longer', '+62 812 345 678 24 jam'),
      ('more digits than the country has', '+65 6123 4567 24'),
      (
        'a send link with no country code',
        'https://api.whatsapp.com/send?phone=0812 3456 7890',
      ),
      ('a link with a broken escape', 'wa.me/62812%2 3456 7890'),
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
