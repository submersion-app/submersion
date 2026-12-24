import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Pure-function AWS Signature Version 4 signing for S3-compatible services.
///
/// No I/O and no clock access: the request time is always a parameter, so
/// every function is deterministic and testable against AWS's published
/// worked examples (see sigv4_signer_test.dart for vector sources).
class SigV4Signer {
  SigV4Signer._();

  static const _unreserved =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

  static String hexEncode(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static String hexSha256(List<int> bytes) => sha256.convert(bytes).toString();

  static List<int> hmacSha256(List<int> key, List<int> message) =>
      Hmac(sha256, key).convert(message).bytes;

  /// kSigning = HMAC(HMAC(HMAC(HMAC("AWS4"+secret, date), region), service),
  /// "aws4_request") -- the SigV4 key-derivation chain.
  static List<int> deriveSigningKey({
    required String secretAccessKey,
    required String dateStamp,
    required String region,
    String service = 's3',
  }) {
    final kDate = hmacSha256(
      utf8.encode('AWS4$secretAccessKey'),
      utf8.encode(dateStamp),
    );
    final kRegion = hmacSha256(kDate, utf8.encode(region));
    final kService = hmacSha256(kRegion, utf8.encode(service));
    return hmacSha256(kService, utf8.encode('aws4_request'));
  }

  /// `20130524T000000Z` -- the x-amz-date header format.
  static String amzDateFormat(DateTime time) {
    final t = time.toUtc();
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${p2(t.month)}${p2(t.day)}T${p2(t.hour)}${p2(t.minute)}${p2(t.second)}Z';
  }

  /// `20130524` -- the credential-scope date.
  static String dateStampFormat(DateTime time) {
    final t = time.toUtc();
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${p2(t.month)}${p2(t.day)}';
  }

  /// RFC 3986 encoding as SigV4 requires it: unreserved characters pass
  /// through, everything else becomes uppercase %XX; '/' survives only when
  /// [encodeSlash] is false (object-key paths).
  static String uriEncode(String input, {bool encodeSlash = true}) {
    final buffer = StringBuffer();
    for (final byte in utf8.encode(input)) {
      final char = String.fromCharCode(byte);
      if (_unreserved.contains(char) || (char == '/' && !encodeSlash)) {
        buffer.write(char);
      } else {
        buffer.write(
          '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
        );
      }
    }
    return buffer.toString();
  }

  /// Query parameters sorted by key, each key and value uriEncoded.
  /// Callers must use unique, unreserved-ASCII keys (true for every
  /// operation this client issues); the sort happens on raw keys.
  static String canonicalQueryString(Map<String, String> queryParams) {
    final keys = queryParams.keys.toList()..sort();
    return keys
        .map((k) => '${uriEncode(k)}=${uriEncode(queryParams[k]!)}')
        .join('&');
  }

  /// The canonical request text: method, encoded path, canonical query
  /// string, canonical headers (lowercased, trimmed, sorted), signed-header
  /// list, payload hash. [headers] must already include `host`.
  static String canonicalRequest({
    required String method,
    required String canonicalUri,
    required Map<String, String> queryParams,
    required Map<String, String> headers,
    required String payloadHash,
  }) {
    final normalized = <String, String>{
      for (final entry in headers.entries)
        entry.key.toLowerCase().trim(): entry.value
            .trim()
            .split(RegExp(r'\s+'))
            .join(' '),
    };
    final names = normalized.keys.toList()..sort();
    final canonicalHeaders = names.map((n) => '$n:${normalized[n]}\n').join();
    final signedHeaders = names.join(';');
    return [
      method,
      canonicalUri,
      canonicalQueryString(queryParams),
      canonicalHeaders,
      signedHeaders,
      payloadHash,
    ].join('\n');
  }

  static String stringToSign({
    required String amzDate,
    required String credentialScope,
    required String canonicalRequestStr,
  }) {
    return [
      'AWS4-HMAC-SHA256',
      amzDate,
      credentialScope,
      hexSha256(utf8.encode(canonicalRequestStr)),
    ].join('\n');
  }

  /// Signs one request and returns the headers to send: `host`,
  /// `x-amz-date`, `x-amz-content-sha256`, every entry of [extraHeaders]
  /// (lowercased), and `authorization`. All returned header names are
  /// lowercase; HTTP header names are case-insensitive.
  ///
  /// [canonicalUri] must already be SigV4-encoded (uriEncode with
  /// encodeSlash: false) and is passed through verbatim -- the caller must
  /// put the identical bytes on the wire. Do not pass host, x-amz-date,
  /// x-amz-content-sha256, or authorization in [extraHeaders]; sign
  /// computes those itself.
  ///
  /// [payloadHash], when given, is [hexSha256] of [payload], already computed:
  /// hashing a large body takes long enough that a caller on the UI isolate
  /// does it elsewhere. Everything else here is a handful of short HMACs.
  static Map<String, String> sign({
    required String method,
    required String host,
    required String canonicalUri,
    Map<String, String> queryParams = const {},
    Map<String, String> extraHeaders = const {},
    required List<int> payload,
    String? payloadHash,
    required String accessKeyId,
    required String secretAccessKey,
    required String region,
    required DateTime requestTime,
    String service = 's3',
  }) {
    final amzDate = amzDateFormat(requestTime);
    final dateStamp = dateStampFormat(requestTime);
    final hash = payloadHash ?? hexSha256(payload);

    final headers = <String, String>{
      'host': host,
      'x-amz-content-sha256': hash,
      'x-amz-date': amzDate,
      for (final entry in extraHeaders.entries)
        entry.key.toLowerCase(): entry.value,
    };

    final canonical = canonicalRequest(
      method: method,
      canonicalUri: canonicalUri,
      queryParams: queryParams,
      headers: headers,
      payloadHash: hash,
    );

    final credentialScope = _credentialScope(dateStamp, region, service);
    final signature = _signatureOf(
      canonical: canonical,
      amzDate: amzDate,
      dateStamp: dateStamp,
      credentialScope: credentialScope,
      secretAccessKey: secretAccessKey,
      region: region,
      service: service,
    );

    final signedHeaderNames = (headers.keys.toList()..sort()).join(';');
    headers['authorization'] =
        'AWS4-HMAC-SHA256 '
        'Credential=$accessKeyId/$credentialScope,'
        'SignedHeaders=$signedHeaderNames,'
        'Signature=$signature';
    return headers;
  }

  /// A presigned URL (SigV4 query-string authentication) for one request
  /// with no headers but `host` and an unsigned payload: what a browser's
  /// video element can fetch on its own (issue #4162).
  ///
  /// [canonicalUri] must already be SigV4-encoded, as for [sign].
  /// [responseParams] are signed in: the headers the server is asked to
  /// answer with (`response-content-disposition`).
  static Uri presign({
    required String method,
    required String scheme,
    required String host,
    required String canonicalUri,
    required String accessKeyId,
    required String secretAccessKey,
    required String region,
    required DateTime requestTime,
    required Duration expiresIn,
    String service = 's3',
    Map<String, String> responseParams = const {},
  }) {
    final amzDate = amzDateFormat(requestTime);
    final dateStamp = dateStampFormat(requestTime);
    final credentialScope = _credentialScope(dateStamp, region, service);
    final queryParams = <String, String>{
      'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
      'X-Amz-Credential': '$accessKeyId/$credentialScope',
      'X-Amz-Date': amzDate,
      'X-Amz-Expires': '${expiresIn.inSeconds}',
      'X-Amz-SignedHeaders': 'host',
      ...responseParams,
    };
    final signature = _signatureOf(
      canonical: canonicalRequest(
        method: method,
        canonicalUri: canonicalUri,
        queryParams: queryParams,
        headers: {'host': host},
        payloadHash: 'UNSIGNED-PAYLOAD',
      ),
      amzDate: amzDate,
      dateStamp: dateStamp,
      credentialScope: credentialScope,
      secretAccessKey: secretAccessKey,
      region: region,
      service: service,
    );
    // Assembled by hand so the wire query is the canonical one, byte for
    // byte; Uri's own encoder differs from SigV4's in places.
    return Uri.parse(
      '$scheme://$host$canonicalUri?'
      '${canonicalQueryString({...queryParams, 'X-Amz-Signature': signature})}',
    );
  }

  static String _credentialScope(
    String dateStamp,
    String region,
    String service,
  ) => '$dateStamp/$region/$service/aws4_request';

  /// The signature of [canonical], the step every SigV4 signing ends with,
  /// header-signed or presigned alike.
  static String _signatureOf({
    required String canonical,
    required String amzDate,
    required String dateStamp,
    required String credentialScope,
    required String secretAccessKey,
    required String region,
    required String service,
  }) {
    final sts = stringToSign(
      amzDate: amzDate,
      credentialScope: credentialScope,
      canonicalRequestStr: canonical,
    );
    final signingKey = deriveSigningKey(
      secretAccessKey: secretAccessKey,
      dateStamp: dateStamp,
      region: region,
      service: service,
    );
    return hexEncode(hmacSha256(signingKey, utf8.encode(sts)));
  }
}
