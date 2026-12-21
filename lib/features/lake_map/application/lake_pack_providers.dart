import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

final _log = LoggerService.forClass(LakePackClient);

/// The longest pause between two tries of a transient failure.
const kLakePackMaxRetryDelay = Duration(minutes: 1);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  final client = LakePackClient();
  ref.onDispose(client.close);
  return client;
});

/// The published lake pack manifest; null when none is published (also
/// answered while the pack re-uploads manifest.json to its release) or on
/// the web (release assets send no CORS headers, issue #1511). Reading it
/// takes the captions of the pack's sources, so a cached lake grid names its
/// survey without waiting for a resolve.
///
/// A failure stays an error, so the lake pack source keeps the resolver from
/// caching another source's grid as final for a lake the pack covers: taken
/// as "no pack", such a grid stayed cached after the pack worked again. A
/// network failure is retried while a screen listens ([lakePackRetry]); a
/// pack that is published but unusable (a proxy's block page, a wrong file
/// at the URL) is not.
///
/// Only a manifest, or a schema this build does not know, is kept once
/// nothing listens. Any other failure, and nothing published, is dropped
/// with the last listener, so the next screen fetches again instead of
/// finding the pack off until the app restarts. A kept manifest is fetched
/// again when its outlines turn out replaced ([lakeLocatorProvider]).
///
/// A fetch that is running is kept until it ends, so a screen closed during
/// a slow download does not throw the download away.
final lakePackManifestProvider = FutureProvider.autoDispose<LakePackManifest?>((
  ref,
) async {
  if (kIsWeb) {
    ref.keepAlive();
    return null;
  }
  final link = ref.keepAlive();
  var keep = false;
  try {
    final manifest = await ref.watch(lakePackClientProvider).fetchManifest();
    keep = manifest != null;
    if (manifest != null) registerLakePackCaptions(manifest);
    return manifest;
  } on LakePackException catch (e) {
    if (!_transient(e)) {
      keep = e.reason == LakePackFailure.unsupportedFormat;
      _log.warning('Lake pack manifest unusable: $e');
    }
    rethrow;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// Finds the lake of a point; null without a manifest. Unusable outlines
/// (a checksum or format failure) are an error that is not retried, as for
/// the manifest. Kept only once the outlines have loaded.
///
/// Like the manifest, a download of the outlines that is running is kept
/// until it ends. The wait for the manifest is not: the manifest keeps its
/// own fetch.
///
/// The pack updates its release in place, so outlines that are missing or
/// do not match may mean the kept manifest is out of date: the manifest is
/// fetched once more, and when the pack now publishes a different one, the
/// kept one is replaced and the locator built again from it. An unchanged
/// manifest is left as it is, so a file that is really missing costs one
/// request more, not a loop.
final lakeLocatorProvider = FutureProvider.autoDispose<LakeLocator?>((
  ref,
) async {
  final client = ref.watch(lakePackClientProvider);
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null || !ref.mounted) return null;
  final link = ref.keepAlive();
  var keep = false;
  try {
    final outlines = await client.fetchOutlines(manifest);
    keep = true;
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    if ((e.reason == LakePackFailure.missing ||
            e.reason == LakePackFailure.checksumMismatch) &&
        await _publishedManifestDiffers(client, manifest) &&
        ref.mounted) {
      _log.info('Lake pack manifest changed; fetching it again');
      ref.invalidate(lakePackManifestProvider);
    } else {
      _log.warning('Lake outlines unusable: $e');
    }
    rethrow;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// Whether the pack now publishes a manifest other than [kept]. A network
/// failure is rethrown, to be retried; an unusable answer is no reason to
/// drop the manifest that works.
Future<bool> _publishedManifestDiffers(
  LakePackClient client,
  LakePackManifest kept,
) async {
  try {
    return await client.fetchManifest() != kept;
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    return e.reason == LakePackFailure.unsupportedFormat;
  }
}

/// [provider]'s value for a resolve, without waiting out a failure: the
/// value it holds, else at once the error it holds, else its first fetch.
/// While a retry is pending the provider's future does not settle, and a
/// network failure is retried for as long as anything listens, so awaiting
/// it held every resolve near the pack's lakes (and every cached lake grid)
/// until the connection came back.
///
/// A resolve reads without listening, so a failure, or no pack published,
/// is not kept by the provider once its fetch ends. Such an outcome is the
/// answer to [ref]'s reads for [kLakePackMaxRetryDelay], as often as a
/// listening screen asks again: fetched afresh by every read, broken
/// outlines were downloaded twice per resolve (for probe and fetch).
///
/// [basis] is what the outcome was read from (the manifest, for the
/// locator): an outcome of another basis is not repeated, so outlines
/// replaced with a new manifest are read from it at once.
Future<T> readSettled<T>(Ref ref, FutureProvider<T> provider, {Object? basis}) {
  final reads = _lastReads[ref] ??= {};
  // Asked before reading: reading a provider that is gone builds it, and
  // building it starts the fetch.
  final last = reads[provider];
  if (last != null &&
      identical(last.basis, basis) &&
      !ref.exists(provider) &&
      clock.now().difference(last.at) < kLakePackMaxRetryDelay) {
    final error = last.error;
    return error == null
        ? Future.value(null as T)
        : Future.error(error, last.stackTrace);
  }
  final state = ref.read(provider);
  if (state.hasValue) return Future.value(state.value as T);
  if (state.hasError) {
    return Future.error(state.error!, state.stackTrace);
  }
  // Its first fetch, settled on its first value or error: listened to, so
  // a failure arrives as itself (not as the provider disposed while
  // loading) and at once even while a screen keeps it retrying.
  final settled = Completer<T>();
  final sub = ref.listen<AsyncValue<T>>(provider, (_, next) {
    if (settled.isCompleted) return;
    if (next.hasValue) {
      settled.complete(next.value as T);
    } else if (next.hasError) {
      settled.completeError(next.error!, next.stackTrace);
    }
  }, fireImmediately: true);
  return settled.future
      .then(
        (value) {
          if (value == null) {
            reads[provider] = _LastRead(null, null, basis);
          } else {
            reads.remove(provider);
          }
          return value;
        },
        onError: (Object e, StackTrace st) {
          reads[provider] = _LastRead(e, st, basis);
          Error.throwWithStackTrace(e, st);
        },
      )
      .whenComplete(sub.close);
}

/// The outcomes [readSettled] repeats, per reading [Ref] and provider.
final _lastReads = Expando<Map<Object, _LastRead>>('lake pack reads');

/// A failure (or, without [error], no pack) a read settled on.
class _LastRead {
  _LastRead(this.error, this.stackTrace, this.basis) : at = clock.now();

  final Object? error;
  final StackTrace? stackTrace;
  final Object? basis;
  final DateTime at;
}

/// The lake locator for a resolve, see [readSettled]. The manifest is read
/// first: while it is being retried the locator, which waits for it, is
/// only loading and holds no error of its own. With no pack published the
/// locator is not built, as it would only fetch the manifest again.
Future<LakeLocator?> readLakeLocator(Ref ref) async {
  final manifest = await readSettled(ref, lakePackManifestProvider);
  if (manifest == null) return null;
  return readSettled(ref, lakeLocatorProvider, basis: manifest);
}

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.autoDispose.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});

/// How long to wait before trying a failed lake pack provider again, or
/// null not to. A transient failure is tried again for as long as a screen
/// listens, with a pause that doubles up to [kLakePackMaxRetryDelay]:
/// Riverpod's default gives up after ten tries, which on a diver's patchy
/// connection is well before the signal comes back. Anything else, a
/// missing or unusable file included, will not change by asking again.
@visibleForTesting
Duration? lakePackRetry(int retryCount, Object error) {
  if (error is! LakePackException || !_transient(error)) return null;
  final delay =
      const Duration(milliseconds: 200) * math.pow(2, math.min(retryCount, 20));
  return delay > kLakePackMaxRetryDelay ? kLakePackMaxRetryDelay : delay;
}

/// A failure that may pass by itself: no connection, or a server error or
/// rate limit. A 4xx such as 403 or 410 will not.
bool _transient(LakePackException e) => switch (e.reason) {
  LakePackFailure.network => true,
  LakePackFailure.httpStatus => switch (e.statusCode) {
    null || 408 || 429 => true,
    final code => code >= 500,
  },
  _ => false,
};
