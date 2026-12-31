import 'dart:convert';

/// The `Content-Disposition` value that makes a browser save an answer as
/// [fileName] rather than show it (RFC 6266).
///
/// The name goes twice. `filename` is plain ASCII, for servers and browsers
/// that read nothing else, with `_` for what it cannot carry; `filename*` is
/// the exact name, percent-encoded UTF-8, which every current browser takes
/// first. The whole value is ASCII, which S3 asks of a signed one.
String attachmentDisposition(String fileName) {
  final plain = fileName.replaceAll(RegExp(r'[^\x20-\x7e]|["\\%]'), '_');
  final exact = StringBuffer();
  for (final byte in utf8.encode(fileName)) {
    if (_unencoded.contains(byte)) {
      exact.writeCharCode(byte);
    } else {
      exact.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return 'attachment; filename="$plain"; filename*=UTF-8\'\'$exact';
}

/// The characters RFC 5987 lets stand as they are, less the few nobody
/// writes: letters, digits, `-`, `.`, `_` and `~`.
final Set<int> _unencoded =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~'
        .codeUnits
        .toSet();
