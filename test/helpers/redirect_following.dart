import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Opens one request that does not follow redirects on its own: a fake host's
/// request, or a request from the guarded inner client.
typedef OpenHop = Future<HttpClientRequest> Function(String method, Uri url);

/// A request from the harness's HttpClient (blocked_network.dart) that follows
/// redirects itself, so every hop goes through the harness's routing.
///
/// A real HttpClient follows a redirect inside dart:io, which asks only
/// findProxy about the next URL: a redirect into a declared fake host would be
/// refused there, and a fake host's own 3xx would never be followed (issue
/// #2575). Here each hop is opened with [OpenHop] instead, so a fake host is
/// answered from memory, a loopback server is reached, and any other host is
/// refused. The rules are dart:io's: which statuses redirect which methods, a
/// 303 to a POST continuing as a GET, [maxRedirects], loop detection,
/// credentials dropped on a cross-origin hop, and [RedirectInfo]s that record
/// the Location as the server gave it.
class RedirectFollowingRequest implements HttpClientRequest {
  RedirectFollowingRequest(this._first, this._openHop) : _current = _first {
    _first.followRedirects = false;
  }

  final HttpClientRequest _first;
  final OpenHop _openHop;

  /// The hop in flight, which [abort] reaches.
  HttpClientRequest _current;

  /// Set by [abort]; no later hop opens once it is.
  Object? _abortError;

  /// The final response, once [close] has been called.
  Future<HttpClientResponse>? _response;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  String get method => _first.method;

  @override
  Uri get uri => _first.uri;

  @override
  HttpHeaders get headers => _first.headers;

  @override
  List<Cookie> get cookies => _first.cookies;

  @override
  HttpConnectionInfo? get connectionInfo => _first.connectionInfo;

  @override
  bool get persistentConnection => _first.persistentConnection;

  @override
  set persistentConnection(bool value) => _first.persistentConnection = value;

  @override
  int get contentLength => _first.contentLength;

  @override
  set contentLength(int value) => _first.contentLength = value;

  @override
  bool get bufferOutput => _first.bufferOutput;

  @override
  set bufferOutput(bool value) => _first.bufferOutput = value;

  @override
  Encoding get encoding => _first.encoding;

  @override
  set encoding(Encoding value) => _first.encoding = value;

  @override
  void add(List<int> data) => _first.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _first.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) => _first.addStream(stream);

  @override
  void write(Object? object) => _first.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _first.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _first.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _first.writeln(object);

  @override
  Future<void> flush() => _first.flush();

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _abortError ??=
        exception ?? const HttpException('Request has been aborted');
    _current.abort(exception, stackTrace);
  }

  /// Completes with the response at the end of the redirects. Before [close],
  /// it carries the first request's own failure, as dart:io's does.
  @override
  Future<HttpClientResponse> get done =>
      _response ?? _first.done.then((_) => _response!);

  @override
  Future<HttpClientResponse> close() => _response ??= _closeFirst();

  Future<HttpClientResponse> _closeFirst() async =>
      _settle(_first, await _first.close(), const []);

  /// Opens the next hop through the harness, unless the request was aborted.
  Future<HttpClientRequest> _open(String method, Uri url) async {
    if (_abortError case final error?) throw error;
    final hop = await _openHop(method, url);
    // An abort that arrived while the hop was opening still stops it. Nothing
    // else listens to that hop, so its failed done is not left uncaught.
    if (_abortError case final error?) {
      hop.done.ignore();
      hop.abort(error);
      throw error;
    }
    hop.followRedirects = false;
    _current = hop;
    return hop;
  }

  /// [response] to [request], followed on if it is a redirect this request
  /// follows, after the [redirects] that led to it.
  Future<HttpClientResponse> _settle(
    HttpClientRequest request,
    HttpClientResponse response,
    List<RedirectInfo> redirects,
  ) async {
    final routed = _RoutedResponse(response, request, redirects, this);
    if (!followRedirects || !routed.isRedirect) return routed;
    await response.drain<void>();
    if (redirects.length >= maxRedirects) {
      throw RedirectException('Redirect limit exceeded', redirects);
    }
    return routed.redirect();
  }
}

/// Headers dart:io carries to another origin only when it is the same one.
const _credentialHeaders = {
  'authorization',
  'www-authenticate',
  'proxy-authorization',
  'proxy-authenticate',
  'cookie',
  'cookie2',
};

/// Headers each hop sets for itself.
const _hopHeaders = {'host', 'content-length', 'transfer-encoding'};

bool _isSameOrigin(Uri a, Uri b) =>
    a.isScheme(b.scheme) && a.host == b.host && a.port == b.port;

/// A response from one hop, which knows the redirects that led to it and
/// opens any further hop through the harness.
class _RoutedResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _RoutedResponse(this._inner, this._request, this.redirects, this._origin)
    : super(_inner);

  final HttpClientResponse _inner;

  /// The hop that got this response.
  final HttpClientRequest _request;

  final RedirectFollowingRequest _origin;

  @override
  final List<RedirectInfo> redirects;

  @override
  int get statusCode => _inner.statusCode;

  @override
  String get reasonPhrase => _inner.reasonPhrase;

  @override
  int get contentLength => _inner.contentLength;

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  bool get persistentConnection => _inner.persistentConnection;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  HttpClientResponseCompressionState get compressionState =>
      _inner.compressionState;

  @override
  X509Certificate? get certificate => _inner.certificate;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  Future<Socket> detachSocket() => _inner.detachSocket();

  @override
  bool get isRedirect => switch (_request.method) {
    'GET' || 'HEAD' => const {
      HttpStatus.movedPermanently,
      HttpStatus.found,
      HttpStatus.seeOther,
      HttpStatus.temporaryRedirect,
      HttpStatus.permanentRedirect,
    }.contains(statusCode),
    'POST' => statusCode == HttpStatus.seeOther,
    _ => false,
  };

  @override
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) async {
    // A 303 to a POST continues as a GET (RFC 2616 section 10.3.4).
    method ??= statusCode == HttpStatus.seeOther && _request.method == 'POST'
        ? 'GET'
        : _request.method;
    if (url == null) {
      final location = headers.value(HttpHeaders.locationHeader);
      if (location == null) {
        throw RedirectException(
          'Server response has no Location header for redirect',
          redirects,
        );
      }
      url = Uri.parse(location);
    }
    if (followLoops != true &&
        redirects.any((redirect) => redirect.location == url)) {
      throw RedirectException('Redirect loop detected', redirects);
    }
    final resolved = _request.uri.resolveUri(url);
    final next = await _origin._open(method, resolved);
    final sameOrigin = _isSameOrigin(resolved, _request.uri);
    _request.headers.forEach((name, values) {
      final key = name.toLowerCase();
      if (_hopHeaders.contains(key) || next.headers[key] != null) return;
      if (_credentialHeaders.contains(key) && !sameOrigin) return;
      for (final value in values) {
        next.headers.add(name, value);
      }
    });
    next.contentLength = 0;
    return _origin._settle(next, await next.close(), [
      ...redirects,
      _Redirect(statusCode, method, url),
    ]);
  }
}

class _Redirect implements RedirectInfo {
  const _Redirect(this.statusCode, this.method, this.location);

  @override
  final int statusCode;

  @override
  final String method;

  @override
  final Uri location;
}
