import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:http/http.dart' as http;

import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_page_reader.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/ssi_site_reference.dart';

/// What asking SSI's locator for a site came back with. The three are kept
/// apart so a read that failed is never told to the diver as a site that
/// does not exist.
sealed class SsiSiteFetch {
  const SsiSiteFetch();
}

/// The locator answered with the site's page, and it could be read.
class SsiSiteFound extends SsiSiteFetch {
  const SsiSiteFound(this.site);

  final SsiDiveSite site;
}

/// The locator has no site with that number.
class SsiSiteNotFound extends SsiSiteFetch {
  const SsiSiteNotFound();
}

/// The locator refused, took too long, could not be reached, sent the
/// request somewhere else, or answered with a page that could not be read.
class SsiSiteFetchFailed extends SsiSiteFetch {
  const SsiSiteFetchFailed();
}

/// Fetches one dive site's public page from SSI's dive site locator,
/// scubago.com (issue #5659), which has no API.
///
/// It asks only the address [ssiSitePageUrl] builds, once per call, naming
/// the app as every other lookup does. Redirects are followed by hand, so
/// that none leads off the locator.
class SsiSiteFetchService {
  SsiSiteFetchService({
    required http.Client client,
    Duration timeout = const Duration(seconds: 10),
  }) : _client = client,
       _timeout = timeout;

  static final _log = LoggerService.forClass(SsiSiteFetchService);

  /// The locator sends a bare host to `www` and may one day send a number
  /// to its full address; more than that is a loop.
  static const _maxRedirects = 3;
  static const _redirectStatuses = {301, 302, 303, 307, 308};

  /// Ten times a site page as the locator serves it (375 KB in December
  /// 2026). More than this is not a site page, and is not kept in memory.
  static const _maxPageBytes = 4 * 1024 * 1024;

  static final _digits = RegExp(r'^[0-9]+$');

  final http.Client _client;

  /// How long one read may take, its redirects followed and its answer
  /// read.
  final Duration _timeout;

  bool _closed = false;

  /// Closes the client. A read still running ends as failed, and is not
  /// logged as a failure: it was abandoned, not refused.
  void close() {
    _closed = true;
    _client.close();
  }

  /// The site numbered [id] on the locator. Anything but digits is asked
  /// of nobody: the address is built from [id], and must name a site.
  Future<SsiSiteFetch> fetch(String id) async {
    final number = _digits.hasMatch(id) ? ssiSiteIdOf(id) : null;
    if (number == null) return const SsiSiteFetchFailed();
    try {
      // One limit for the whole read: a redirect is not a fresh start.
      final deadline = clock.now().add(_timeout);
      var url = ssiSitePageUrl(number);
      for (var hops = 0; ; hops++) {
        final left = deadline.difference(clock.now());
        if (left <= Duration.zero) throw TimeoutException('No time left');
        final response = await _get(url, within: left);
        final status = response.statusCode;
        if (status == 404 || status == 410) return const SsiSiteNotFound();
        if (_redirectStatuses.contains(status)) {
          final target = _targetOf(response, from: url);
          // The locator's own word for a number it does not know.
          if (_isNotFoundPage(target)) return const SsiSiteNotFound();
          // Another site's page is not followed to: it may hold a place
          // that names no address, which would be read as this site.
          final named = ssiSiteIdOf(target.toString());
          if (named != null && named != number) throw const _Misdirected();
          if (hops == _maxRedirects) throw const _Misdirected();
          url = target;
          continue;
        }
        if (status != 200) throw _Refused(status);
        final site = readSsiSitePage(
          utf8.decode(response.bodyBytes, allowMalformed: true),
          id: number,
        );
        if (site == null) throw const FormatException('No place on the page');
        return SsiSiteFound(site);
      }
    } on Exception catch (e, stackTrace) {
      if (!_closed) {
        _log.warning(
          'SSI dive site read failed: ${_reasonOf(e)}',
          stackTrace: stackTrace,
        );
      }
      return const SsiSiteFetchFailed();
    }
  }

  /// [url]'s answer, or a [TimeoutException] once [within] has passed. The
  /// request ends with the wait: one that is only no longer waited for
  /// would go on reading its answer, and each Try again would add another.
  /// The client is told to end it, and the answer is let go of here as
  /// well, whether or not the client does.
  Future<http.Response> _get(Uri url, {required Duration within}) {
    final ended = Completer<void>();
    final request =
        http.AbortableRequest('GET', url, abortTrigger: ended.future)
          ..followRedirects = false
          ..headers['User-Agent'] = LocationService.userAgent;
    return _client
        .send(request)
        .then((streamed) => _bounded(streamed, until: ended.future))
        .timeout(
          within,
          onTimeout: () {
            ended.complete();
            throw TimeoutException('No answer in time', within);
          },
        );
  }

  /// [streamed] read whole, unless it is larger than a site page can be.
  /// The reading stops when [until] completes, and an answer that comes
  /// after that is not read at all.
  ///
  /// The answer is always listened to, and let go of by cancelling: unread,
  /// it would hold its connection open.
  static Future<http.Response> _bounded(
    http.StreamedResponse streamed, {
    required Future<void> until,
  }) {
    final read = Completer<http.Response>();
    final bytes = BytesBuilder(copy: false);
    late final StreamSubscription<List<int>> body;
    void fail(Object error, [StackTrace? stackTrace]) {
      if (!read.isCompleted) read.completeError(error, stackTrace);
    }

    void refuse() {
      unawaited(body.cancel());
      fail(const _TooLarge());
    }

    body = streamed.stream.listen(
      (chunk) {
        bytes.add(chunk);
        if (bytes.length > _maxPageBytes) refuse();
      },
      onError: fail,
      onDone: () {
        if (read.isCompleted) return;
        try {
          read.complete(
            http.Response.bytes(
              bytes.takeBytes(),
              streamed.statusCode,
              headers: streamed.headers,
            ),
          );
        } catch (error, stackTrace) {
          fail(error, stackTrace);
        }
      },
      cancelOnError: true,
    );
    if ((streamed.contentLength ?? 0) > _maxPageBytes) refuse();
    // No one waits for the answer any more: it stays unfinished.
    unawaited(until.then((_) => body.cancel()));
    return read.future;
  }

  /// Where [response] sends the request, which must still be the locator.
  static Uri _targetOf(http.Response response, {required Uri from}) {
    final location = response.headers['location']?.trim() ?? '';
    if (location.isEmpty) throw const _Misdirected();
    final Uri target;
    try {
      target = from.resolve(location);
    } on FormatException {
      throw const _Misdirected();
    }
    if (!isSsiHost(target)) throw const _Misdirected();
    return target;
  }

  /// Whether [url] is the locator's "not found" page, `/en/404`, and not
  /// the page of the site numbered 404.
  static bool _isNotFoundPage(Uri url) {
    final segments = ssiPathSegments(url);
    return segments.isNotEmpty &&
        segments.last == '404' &&
        !segments.contains('divesite');
  }

  /// Why a read failed, for the log. The exception itself is not logged: it
  /// can quote the request's address or the answer, and with them the site
  /// the diver asked for, in a file attached to public bug reports.
  static String _reasonOf(Exception e) => switch (e) {
    _Refused(:final status) => 'status $status',
    _Misdirected() => 'redirect not followed',
    _TooLarge() => 'page too large',
    TimeoutException() => 'no answer in time',
    FormatException() => 'unreadable page',
    http.ClientException() => 'no connection',
    _ => '${e.runtimeType}',
  };
}

/// An answer other than 200, a redirect, or "no such site".
class _Refused implements Exception {
  const _Refused(this.status);

  final int status;
}

/// A redirect with no address, off the locator, to another site's page, or
/// one too many.
class _Misdirected implements Exception {
  const _Misdirected();
}

/// An answer larger than a site page can be.
class _TooLarge implements Exception {
  const _TooLarge();
}
