import 'dart:convert';

/// Decodes [bytes] as UTF-8, or as Latin-1 when they are not valid UTF-8.
///
/// For text from devices that write UTF-8 but whose older files or firmware
/// may still write Latin-1, such as the Seacraft ENC console (#6035). Plain
/// ASCII reads the same either way; a Latin-1 byte above 0x7F almost never
/// forms a valid UTF-8 sequence, so the fallback catches such files.
String decodeUtf8OrLatin1(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes, allowInvalid: true);
  }
}
