// State + notifier for the Manifest mode panel inside the URL tab
// (Phase 3b, Task 13).
//
// Adapted from plan
// `docs/design/plans/2026-04-28-media-source-extension-phase3b.md`
// Task 13. Deviations from the plan code:
//
// - The plan re-declares `manifestFetchServiceProvider` here (with an
//   `UnimplementedError` body, expecting tests to override it). The
//   provider already exists in
//   `lib/features/media/presentation/providers/media_resolver_providers.dart`
//   (added by Task 7 / wired by Task 12). To avoid two competing
//   providers with the same name, this file imports the existing one and
//   reuses it for the `manifestTabProvider` composition. Tests override
//   the same provider — no behavioral change.
//
// - `ManifestTabFetching` and `ManifestTabError` carry the URL string
//   they were triggered with so the panel widget can keep the field
//   populated across the async boundary. The plan code has the same
//   shape.
//
// - `changeFormatOverride` re-fetches with the override (matching the
//   plan's semantics). On a `ManifestFetchNotModified` outcome it
//   returns the current preview but with the new override marker —
//   exactly what the plan describes ("Re-show old preview with the new
//   override marker").
import 'package:flutter_riverpod/legacy.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';

/// Sealed discriminated union describing the lifecycle of the Manifest
/// mode panel: paste-URL → fetch → preview → (subscribe / commit).
///
/// State machine:
/// ```
/// idle
///   -> fetching       (Fetch tap)
///        -> showingPreview(success)
///        -> error(message)
///   -> committing     (Import tap, wired in Task 14)
///        -> idle      (after success snackbar)
/// ```
sealed class ManifestTabState {
  const ManifestTabState();
}

/// Initial state — the URL field is empty (or the user is typing).
class ManifestTabIdle extends ManifestTabState {
  const ManifestTabIdle();
}

/// In flight: the user tapped Fetch and we are awaiting
/// [ManifestFetchService.fetch]. The original [url] is preserved so the
/// panel can keep the input field populated.
class ManifestTabFetching extends ManifestTabState {
  final String url;
  const ManifestTabFetching(this.url);
}

/// Successful fetch and parse. The preview pane renders [result].
///
/// [formatOverride] is the user's manual format selection (if any),
/// applied via the format-chip dropdown. [subscribe] / [pollIntervalSeconds]
/// are bound to the Subscribe checkbox + poll-interval dropdown; Task 14
/// wires the actual subscription persistence on Import.
class ManifestTabShowingPreview extends ManifestTabState {
  final String url;
  final ManifestParseResult result;
  final ManifestFormat? formatOverride;
  final bool subscribe;
  final int pollIntervalSeconds;

  const ManifestTabShowingPreview({
    required this.url,
    required this.result,
    this.formatOverride,
    this.subscribe = false,
    this.pollIntervalSeconds = 86400,
  });

  ManifestTabShowingPreview copyWith({
    ManifestParseResult? result,
    ManifestFormat? formatOverride,
    bool? subscribe,
    int? pollIntervalSeconds,
  }) {
    return ManifestTabShowingPreview(
      url: url,
      result: result ?? this.result,
      formatOverride: formatOverride ?? this.formatOverride,
      subscribe: subscribe ?? this.subscribe,
      pollIntervalSeconds: pollIntervalSeconds ?? this.pollIntervalSeconds,
    );
  }
}

/// Terminal failure — bad URL, HTTP error, sniff failure, parse failure,
/// or 304 Not-Modified (which is treated as "nothing new to preview").
class ManifestTabError extends ManifestTabState {
  final String url;
  final String message;

  /// The source asked for credentials (HTTP 401, or a share without a
  /// saved password), so the panel can offer to enter them.
  final bool unauthorized;

  /// The source's own reason, kept when [message] replaces it with a
  /// generic hint (e.g. "needs its password" vs "did not accept it").
  final String? detail;
  const ManifestTabError({
    required this.url,
    required this.message,
    this.unauthorized = false,
    this.detail,
  });
}

/// In flight: the user tapped Import and we are awaiting the commit /
/// subscription persistence. Task 14 wires the actual commit flow.
class ManifestTabCommitting extends ManifestTabState {
  final ManifestTabShowingPreview from;
  const ManifestTabCommitting(this.from);
}

/// StateNotifier driving the Manifest panel. Mirrors the URL tab notifier
/// pattern: a single sealed state, a handful of intent-named methods that
/// transition between states, and a concrete subclass-friendly setter
/// for the "subscribe" + "poll interval" inputs.
class ManifestTabNotifier extends StateNotifier<ManifestTabState> {
  ManifestTabNotifier({required ManifestFetchService fetchService})
    : _fetchService = fetchService,
      super(const ManifestTabIdle());

  final ManifestFetchService _fetchService;

  /// Counts what the user asked for: a read, an import, a reset. A read or
  /// an import answers only while nothing was asked since, or a slow read of
  /// one album would replace the one being added now.
  int _request = 0;

  bool _isCurrent(int request) => mounted && request == _request;

  final _log = LoggerService.forClass(ManifestTabNotifier);

  /// Triggered by the Fetch button. Validates the URL, transitions to
  /// `Fetching`, then either `ShowingPreview` (success) or `Error`
  /// (any failure mode).
  /// [subscribe] is what the preview starts with. The Synology Photos page
  /// passes true (issue #5984): an album is added to be kept up to date,
  /// while the photo picker's URL tab keeps a one-off import as its default.
  /// Passed per fetch, not kept here: a retry says it again.
  Future<void> fetch(String urlText, {bool subscribe = false}) async {
    final request = ++_request;
    final trimmed = urlText.trim();
    final url = Uri.tryParse(trimmed);
    if (url == null || !url.hasScheme || !url.hasAuthority) {
      // TODO(media): l10n
      state = ManifestTabError(url: trimmed, message: 'Invalid URL');
      return;
    }
    state = ManifestTabFetching(trimmed);
    final outcome = await _fetchService.fetch(url);
    if (!_isCurrent(request)) return;
    switch (outcome) {
      case ManifestFetchSuccess():
        state = ManifestTabShowingPreview(
          url: trimmed,
          result: outcome.parsed,
          subscribe: subscribe,
        );
      case ManifestFetchNotModified():
        // TODO(media): l10n
        state = ManifestTabError(
          url: trimmed,
          message: 'Server reports unchanged',
        );
      case ManifestFetchFailure():
        // TODO(media): l10n
        final reason = outcome.unauthorized
            ? 'Unauthorized — sign in via Settings → Network Sources'
            : outcome.message;
        state = ManifestTabError(
          url: trimmed,
          message: reason,
          unauthorized: outcome.unauthorized,
          detail: outcome.message,
        );
    }
  }

  /// Triggered by the format-chip dropdown when the user wants to override
  /// the auto-detected format. Re-fetches with the new format. A 304 is
  /// treated as "no body change, just remember the override marker"
  /// because the parsed result is still the same bytes.
  Future<void> changeFormatOverride(ManifestFormat? format) async {
    final current = state;
    if (current is! ManifestTabShowingPreview) return;
    final request = ++_request;
    state = ManifestTabFetching(current.url);
    final url = Uri.parse(current.url);
    final outcome = await _fetchService.fetch(url, formatOverride: format);
    if (!_isCurrent(request)) return;
    switch (outcome) {
      case ManifestFetchSuccess():
        state = ManifestTabShowingPreview(
          url: current.url,
          result: outcome.parsed,
          formatOverride: format,
          subscribe: current.subscribe,
          pollIntervalSeconds: current.pollIntervalSeconds,
        );
      case ManifestFetchFailure():
        // TODO(media): l10n
        final reason = outcome.unauthorized
            ? 'Unauthorized — sign in via Settings → Network Sources'
            : outcome.message;
        state = ManifestTabError(
          url: current.url,
          message: reason,
          unauthorized: outcome.unauthorized,
          detail: outcome.message,
        );
      case ManifestFetchNotModified():
        // 304 → re-show the existing preview but with the new override
        // marker recorded.
        state = current.copyWith(formatOverride: format);
    }
  }

  /// Toggle the "Subscribe to updates" checkbox in the preview pane. Only
  /// valid in [ManifestTabShowingPreview]; no-op otherwise.
  void setSubscribe(bool subscribe) {
    final s = state;
    if (s is ManifestTabShowingPreview) {
      state = s.copyWith(subscribe: subscribe);
    }
  }

  /// Set the poll interval (in seconds) chosen via the dropdown. Only
  /// valid in [ManifestTabShowingPreview]; no-op otherwise.
  void setPollInterval(int seconds) {
    final s = state;
    if (s is ManifestTabShowingPreview) {
      state = s.copyWith(pollIntervalSeconds: seconds);
    }
  }

  /// Drop back to the idle state (used by the panel's "try again" /
  /// reset path after an error).
  void reset() {
    _request++;
    state = const ManifestTabIdle();
  }

  /// Shows [message] for [url] without reading it: a page that only takes
  /// a certain kind of link refuses the others before any request.
  void refuse(String url, String message) {
    _request++;
    state = ManifestTabError(url: url, message: message);
  }

  /// Triggered by the Import button. Transitions
  /// `ShowingPreview` -> `Committing` -> `Idle` (success) or
  /// `Committing` -> `Error` (failure).
  ///
  /// The actual ingest / subscription persistence logic is provided by the
  /// caller via [onCommit] so the notifier stays decoupled from concrete
  /// repositories — the panel widget knows how to talk to
  /// [ManifestSubscriptionRepository] and [NetworkFetchPipeline]; the
  /// notifier just owns the state transitions.
  ///
  /// No-op outside [ManifestTabShowingPreview].
  Future<void> commit({
    required Future<void> Function(ManifestTabShowingPreview preview) onCommit,
  }) async {
    final s = state;
    if (s is! ManifestTabShowingPreview) return;
    final request = ++_request;
    state = ManifestTabCommitting(s);
    try {
      await onCommit(s);
      if (!_isCurrent(request)) return;
      state = const ManifestTabIdle();
    } catch (e, stack) {
      if (!_isCurrent(request)) {
        // The panel shows something else by now, or is gone.
        _log.warning('An import failed', error: e, stackTrace: stack);
        return;
      }
      // TODO(media): l10n
      state = ManifestTabError(url: s.url, message: '$e');
    }
  }
}

/// A provider of one panel's state.
typedef ManifestTabProvider =
    StateNotifierProvider<ManifestTabNotifier, ManifestTabState>;

/// StateNotifierProvider for the Manifest panel. Composes the existing
/// [manifestFetchServiceProvider] from
/// `media_resolver_providers.dart` so both the panel and the
/// subscription poller share one fetch service instance.
final manifestTabProvider =
    StateNotifierProvider<ManifestTabNotifier, ManifestTabState>(
      (ref) => ManifestTabNotifier(
        fetchService: ref.watch(manifestFetchServiceProvider),
      ),
    );

/// The Add album page's own panel state (issue #5984). Apart from
/// [manifestTabProvider], or an album read there and not imported would show
/// up in the photo picker's URL tab.
final synologyAddAlbumTabProvider =
    StateNotifierProvider<ManifestTabNotifier, ManifestTabState>(
      (ref) => ManifestTabNotifier(
        fetchService: ref.watch(manifestFetchServiceProvider),
      ),
    );
