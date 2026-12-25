import 'dart:async';

import 'package:http/http.dart' as http;

/// A video's length in bytes where the server said, and whether the server
/// refuses to hand the video out.
typedef SizeProbe = ({int? length, bool refused});

const SizeProbe _unknown = (length: null, refused: false);
const SizeProbe _refused = (length: null, refused: true);

final _contentRangeTotal = RegExp(r'^bytes\s+\d+-\d+/(\d+)$');

/// Asks for one byte of the video at [url] to learn how long it is. Never
/// throws: no answer within [timeout] is an unknown length. A server that
/// ignores the range answers with the whole video, whose body is let go
/// unread.
Future<SizeProbe> probeVideoSize(
  http.Client client,
  Uri url, {
  Map<String, String> headers = const {},
  Duration timeout = const Duration(seconds: 10),
}) async {
  try {
    final request = http.Request('GET', url)
      ..headers.addAll(headers)
      ..headers['Range'] = 'bytes=0-0';
    final response = await client.send(request).timeout(timeout);
    // Never waited on: the headers have said everything there is to know.
    unawaited(
      response.stream.listen(null, onError: (_) {}).cancel().catchError((_) {}),
    );
    return _read(response);
  } on Object {
    return _unknown;
  }
}

SizeProbe _read(http.StreamedResponse response) {
  final status = response.statusCode;
  if (status == 401 || status == 403 || status == 404) return _refused;
  if (status < 200 || status >= 300) return _unknown;
  // A share answers an error as JSON, and a login page in front as HTML,
  // both with a 200.
  final type = response.headers['content-type'] ?? '';
  if (type.contains('json') || type.contains('html')) return _refused;
  if (status != 206) return (length: response.contentLength, refused: false);
  final total = _contentRangeTotal.firstMatch(
    response.headers['content-range']?.trim() ?? '',
  );
  return (
    length: total == null ? null : int.tryParse(total.group(1)!),
    refused: false,
  );
}
