import 'dart:async';

import 'package:http/http.dart' as http;

/// [client]'s answer to [request], or a [TimeoutException] once none has
/// come within [limit]. An answer that comes after that is let go unread:
/// nobody waits for it, and it would hold its connection.
Future<http.StreamedResponse> sendWithin(
  http.Client client,
  http.BaseRequest request,
  Duration limit,
) async {
  var gaveUp = false;
  final sent = client.send(request).then((response) {
    if (gaveUp) letGoUnread(response);
    return response;
  });
  return sent.timeout(
    limit,
    onTimeout: () {
      gaveUp = true;
      throw TimeoutException('The server did not answer', limit);
    },
  );
}

/// Ends [response] without reading its body, which can be a whole video.
/// Never waited on: its headers have said everything there is to know.
void letGoUnread(http.StreamedResponse response) => unawaited(
  response.stream.listen(null, onError: (_) {}).cancel().catchError((_) {}),
);
