// Manifest mode panel inside the URL tab.
//
// The panel renders one of four bodies based on the [ManifestTabState]
// discriminated union:
//
// - [ManifestTabIdle]            -> hint text "Paste a manifest URL to begin."
// - [ManifestTabFetching]        -> CircularProgressIndicator
// - [ManifestTabError]           -> red error message
// - [ManifestTabShowingPreview]  -> [ManifestPreviewPane] + Subscribe
//                                   checkbox + poll-interval dropdown +
//                                   Import button
// - [ManifestTabCommitting]      -> CircularProgressIndicator
//
// The Import button resolves the entries, opens the import review so each
// one gets a dive or a site, then creates a `MediaSubscription` row and
// inserts the decided entries under it. The schema's unique partial index
// `(subscription_id, entry_key)` requires a non-null subscriptionId, so
// with Subscribe OFF a sentinel `isActive: false` row is created per
// one-shot import (and torn down on Undo); with Subscribe ON the row is
// active and polled. Both paths show a snackbar with an Undo action that
// deletes the inserted [MediaItem] rows AND, for one-shot imports, the
// sentinel subscription.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/synology_nas_rows.dart';
import 'package:submersion/features/media/data/services/dive_link_matcher.dart';
import 'package:submersion/features/media/data/services/manifest_entry_adoption.dart';
import 'package:submersion/features/media/data/services/network_import_targets.dart';
import 'package:submersion/features/media/data/services/subscription_poller.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/import_candidate.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/pages/media_import_review_page.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media/presentation/widgets/manifest_preview_pane.dart';
import 'package:submersion/features/media/presentation/widgets/poll_interval_options.dart';
import 'package:submersion/features/media/presentation/widgets/synology_password_form.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Standard poll-interval choices surfaced in the dropdown, shared with the
/// subscription's edit dialog.
const List<PollIntervalOption> _kPollIntervals = kPollIntervalOptions;

class ManifestModePanel extends ConsumerStatefulWidget {
  const ManifestModePanel({
    super.key,
    this.urlLabel,
    this.urlHint,
    this.idleHint,
    this.fetchLabel,
    this.alwaysSubscribe = false,
    this.notAShareMessage,
    this.onImported,
    this.tabProvider,
  });

  /// Where the panel keeps its state; null shares [manifestTabProvider].
  final ManifestTabProvider? tabProvider;

  /// The read button's label; null keeps the manifest wording.
  final String? fetchLabel;

  /// Whether every import subscribes, with no Subscribe switch to turn off
  /// (issue #5984): an album is added to be kept up to date, and a one-off
  /// import would leave a paused subscription the album list does not show.
  final bool alwaysSubscribe;

  /// When set, only a Synology Photos share link is read, and anything else
  /// is refused with this message (issue #5984): the album list shows only
  /// shares, so a feed added here would vanish from it.
  final String? notAShareMessage;

  /// Runs after an import committed, e.g. to return to the album list.
  final VoidCallback? onImported;

  /// The URL field's label, its hint and the text shown before anything
  /// was read; null keeps the manifest wording. The Synology Photos page
  /// asks for a share link instead (issue #5984).
  final String? urlLabel;
  final String? urlHint;
  final String? idleHint;

  @override
  ConsumerState<ManifestModePanel> createState() => _ManifestModePanelState();
}

class _ManifestModePanelState extends ConsumerState<ManifestModePanel> {
  final TextEditingController _urlController = TextEditingController();

  ManifestTabProvider get _tab => widget.tabProvider ?? manifestTabProvider;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    final notifier = ref.read(_tab.notifier);
    final refusal = widget.notAShareMessage;
    final text = _urlController.text.trim();
    if (refusal != null && SynologyShareLink.tryParseShareUrl(text) == null) {
      notifier.refuse(text, refusal);
      return;
    }
    await notifier.fetch(text, subscribe: widget.alwaysSubscribe);
  }

  /// Triggered by the Import button on the preview pane. Resolves the
  /// entries, lets the user give each one a dive or a site in
  /// [MediaImportReviewPage], and only then creates the subscription row
  /// and inserts the decided entries. Drives the notifier through
  /// `ShowingPreview -> Committing -> Idle` around all of that.
  ///
  /// Captures the [ScaffoldMessenger] and [Navigator] before the await so
  /// the snackbar and the pushed review fire correctly across the async
  /// gap, and bails out via `mounted` if the user navigated away.
  Future<void> _commit() async {
    final current = ref.read(_tab);
    if (current is ManifestTabShowingPreview &&
        SynologyShareLink.tryParseShareLink(Uri.parse(current.url)) != null) {
      return _commitShare();
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    String? committedSubscriptionId;
    List<String>? committedMediaIds;
    var adopted = 0;
    var reused = false;
    bool subscriptionPersisted = false;

    await ref
        .read(_tab.notifier)
        .commit(
          onCommit: (shown) async {
            // A page that always subscribes does so whatever the preview
            // was read with (a password retry reads it again).
            final preview = widget.alwaysSubscribe
                ? shown.copyWith(subscribe: true)
                : shown;
            final pipeline = ref.read(networkFetchPipelineProvider);
            final prepared = await _prepareCommit(preview);
            final resolved = await pipeline.resolveManifestEntries(
              prepared.fresh,
            );
            Future<ImportReviewResult> confirm(
              Map<String, MediaAttachTarget> targets,
            ) async {
              final sub = await _subscriptionFor(preview, prepared.existing);
              reused = prepared.existing != null;
              subscriptionPersisted = reused || preview.subscribe;
              committedSubscriptionId = sub.id;
              adopted = await applyManifestAdoption(
                ref.read(mediaRepositoryProvider),
                prepared.plan,
                sub.id,
              );
              // Only a subscription takes rows of other albums over, as in
              // [_commitShare]; a feed has none to take anyway.
              if (subscriptionPersisted) {
                adopted += await takeOverSynologyRows(
                  ref.read(mediaRepositoryProvider),
                  prepared.cross.takeOver,
                  sub.id,
                );
              }
              final requests = requestsFromReview(resolved, targets);
              final ids = await pipeline.insertResolved(
                requests,
                subscriptionId: sub.id,
              );
              committedMediaIds = ids;
              return ImportReviewResult(
                linked: ids.length,
                skipped: resolved.length - requests.length,
              );
            }

            // Nothing left to review: every entry is already in the
            // subscription or was taken over from a deleted one.
            if (resolved.isEmpty) {
              await confirm(const {});
              return;
            }
            if (!mounted) return;
            await navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => MediaImportReviewPage(
                  candidates: candidatesFor(resolved),
                  onConfirm: confirm,
                ),
              ),
            );
          },
        );

    if (!mounted) return;
    final ids = committedMediaIds;
    final subId = committedSubscriptionId;
    if (ids == null || subId == null) {
      // Cancelled in the review, or the fetch failed (the notifier state
      // machine has already moved to [ManifestTabError] and the panel body
      // renders the message): nothing was created.
      return;
    }
    final undo = _undoServices();
    messenger.showSnackBar(
      SnackBar(
        // TODO(media): l10n, pluralization
        content: Text(
          '${reused ? 'Already subscribed. ' : ''}'
          'Imported ${ids.length} new entr${ids.length == 1 ? 'y' : 'ies'}'
          '${adopted > 0 ? ', took over $adopted already in the library' : ''}',
        ),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(
          // TODO(media): l10n
          label: 'Undo',
          onPressed: () => _undoCommit(
            undo,
            mediaIds: ids,
            subscriptionId: subId,
            // Keep the user-created subscription if Subscribe was on; the
            // user explicitly opted in to recurring polling. Only the
            // sentinel one-shot subscription is torn down, and never one
            // that existed before this import.
            deleteSubscription: !subscriptionPersisted,
          ),
        ),
      ),
    );
    widget.onImported?.call();
  }

  /// What an import of [preview] has to do before anything is written: the
  /// subscription that already reads this URL, if any, and how the entries
  /// it does not hold yet split into rows left behind by a deleted
  /// subscription and entries that are new to the library.
  ///
  /// Pasting a feed that is already subscribed must not open a second
  /// subscription: each one keys its rows on its own id, so both would
  /// import every entry and every photo would appear twice.
  ///
  /// A shared album's entries are also checked against the other albums of
  /// its NAS (issue #5983): a photo one of them holds is not imported again,
  /// and a row one of them dropped is taken over. [fresh] is what is left to
  /// import.
  Future<
    ({
      ManifestSubscription? existing,
      ManifestAdoptionPlan plan,
      CrossAlbumPlan cross,
      List<ManifestEntry> fresh,
    })
  >
  _prepareCommit(ManifestTabShowingPreview preview) async {
    final mediaRepo = ref.read(mediaRepositoryProvider);
    final existing = await ref
        .read(manifestSubscriptionRepositoryProvider)
        .findByManifestUrl(preview.url);
    final pending = existing == null
        ? preview.result.entries
        : await entriesNotYetIn(mediaRepo, existing.id, preview.result.entries);
    final plan = await planManifestAdoption(mediaRepo, pending);
    final share = SynologyShareLink.tryParseShareUrl(preview.url);
    final nasRows = SynologyNasRows();
    final cross = share == null
        ? CrossAlbumPlan.empty
        : planSynologyCrossAlbum(
            plan.fresh,
            // Another diver's row of a shared photo is theirs.
            await sameDiverRows(
              await nasRows.otherAlbumsOf(
                share,
                excludeSubscriptionId: existing?.id ?? '',
                items: synologyItemsOf(plan.fresh),
              ),
              ref.read(currentDiverIdProvider),
              nasRows.diversOf,
            ),
            // A one-off import moves no rows, so it imports what a
            // subscription would take over.
            takesOver: preview.subscribe || (existing?.isActive ?? false),
          );
    return (
      existing: existing,
      plan: plan,
      cross: cross,
      fresh: share == null ? plan.fresh : cross.fresh,
    );
  }

  /// The subscription an import writes under: the one that already reads
  /// the URL, switched on when this import asked for polling, or a new one.
  ///
  /// Every commit needs a subscription row because the pipeline keys
  /// manifest rows on it (the partial unique index on
  /// `(subscription_id, entry_key)`). Subscribe off means an inert
  /// `isActive: false` row that Undo removes.
  Future<ManifestSubscription> _subscriptionFor(
    ManifestTabShowingPreview preview,
    ManifestSubscription? existing,
  ) async {
    final subRepo = ref.read(manifestSubscriptionRepositoryProvider);
    if (existing != null) {
      if (preview.subscribe && !existing.isActive) {
        await subRepo.setActive(existing.id, true);
      }
      return existing;
    }
    // A shared album is named after the album, so two albums on one NAS
    // can be told apart wherever the app reports on them.
    final title = preview.result.title;
    final isShare =
        SynologyShareLink.tryParseShareLink(Uri.parse(preview.url)) != null;
    return subRepo.createSubscription(
      manifestUrl: preview.url,
      format: preview.formatOverride ?? preview.result.format,
      pollIntervalSeconds: preview.pollIntervalSeconds,
      isActive: preview.subscribe,
      displayName: isShare && title != null && title.isNotEmpty ? title : null,
    );
  }

  /// Imports a Synology Photos share the way its subscription polls it: only
  /// photos with a confident dive match are linked, the rest wait for a
  /// later poll (or a dive that does not exist yet).
  ///
  /// A shared album easily holds hundreds of photos. The review page asks for
  /// one suggestion per row and rebuilds as each arrives, which does not
  /// scale to that, and nobody wants to tick hundreds of rows by hand.
  Future<void> _commitShare() async {
    final messenger = ScaffoldMessenger.of(context);
    String? committedSubscriptionId;
    List<String>? committedMediaIds;
    var skipped = 0;
    var adopted = 0;
    var held = 0;
    var reused = false;
    var switchedOn = false;
    var subscribe = false;
    String? shareUrl;
    // The rows taken over from other albums, as they were before, for Undo.
    var takenOver = const <MediaItem>[];

    await ref
        .read(_tab.notifier)
        .commit(
          onCommit: (shown) async {
            // A page that always subscribes does so whatever the preview
            // was read with (a password retry reads it again).
            final preview = widget.alwaysSubscribe
                ? shown.copyWith(subscribe: true)
                : shown;
            final pipeline = ref.read(networkFetchPipelineProvider);
            final prepared = await _prepareCommit(preview);
            final resolved = await pipeline.resolveManifestEntries(
              prepared.fresh,
            );
            final decided = await requestsForConfidentMatches(
              resolved,
              DiveLinkMatcher(diveRepository: ref.read(diveRepositoryProvider)),
              diverId: ref.read(currentDiverIdProvider),
            );
            final sub = await _subscriptionFor(preview, prepared.existing);
            reused = prepared.existing != null;
            switchedOn = reused && !sub.isActive && preview.subscribe;
            committedSubscriptionId = sub.id;
            shareUrl = preview.url;
            subscribe = reused
                ? sub.isActive || preview.subscribe
                : preview.subscribe;
            adopted = await applyManifestAdoption(
              ref.read(mediaRepositoryProvider),
              prepared.plan,
              sub.id,
            );
            // Only a subscription takes rows of other albums over: a one-off
            // import's Undo removes its own rows, not the ones it moved.
            if (subscribe) {
              takenOver = [
                for (final v in prepared.cross.takeOver.values) v.row,
              ];
              adopted += await takeOverSynologyRows(
                ref.read(mediaRepositoryProvider),
                prepared.cross.takeOver,
                sub.id,
              );
            }
            committedMediaIds = await pipeline.insertResolved(
              decided.requests,
              subscriptionId: sub.id,
            );
            skipped = decided.skipped;
            held = prepared.cross.heldElsewhere.length;
          },
        );

    if (!mounted) return;
    final ids = committedMediaIds;
    final subId = committedSubscriptionId;
    if (ids == null || subId == null) return;
    final undo = _undoServices(share: true);
    final alwaysSubscribe = widget.alwaysSubscribe;
    messenger.showSnackBar(
      SnackBar(
        // TODO(media): l10n, pluralization
        content: Text(
          '${reused ? 'This album is already subscribed; added what was new. ' : ''}'
          'Linked ${ids.length} new photos to dives'
          '${adopted > 0 ? ', took over $adopted already in the library' : ''}. '
          '$skipped without a matching dive'
          '${subscribe ? ' are checked again on the next poll.' : '.'}'
          // A photo another album of the NAS holds is not added twice
          // (issue #5983).
          '${held > 0 ? ' $held already in the library through another album.' : ''}',
        ),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          // TODO(media): l10n
          label: 'Undo',
          onPressed: () => _undoCommit(
            undo,
            mediaIds: ids,
            subscriptionId: subId,
            // A subscription that existed before this import is never
            // removed by its Undo. One this page made is, although it
            // polls: the diver had no say in subscribing, and it would
            // import every photo again.
            deleteSubscription: !reused && (!subscribe || alwaysSubscribe),
            // Likewise one it switched on again goes back to paused.
            pauseSubscription: switchedOn && alwaysSubscribe,
            tookOverFrom: adopted > 0 ? shareUrl : null,
            takenOver: takenOver,
          ),
        ),
      ),
    );
    widget.onImported?.call();
  }

  /// Reverses a prior [_commit]: deletes each inserted [MediaItem] row,
  /// and (for one-shot imports only) deletes the sentinel subscription
  /// row. When the user opted into a real subscription (`Subscribe` ON),
  /// the subscription stays — only the imported entries are removed.
  ///
  /// [pauseSubscription] is for a subscription that was paused until this
  /// import switched it on: it is paused again, not removed.
  ///
  /// [tookOverFrom] is the share whose import took rows of other albums
  /// over, and [takenOver] those rows as they were: once its subscription is
  /// gone or paused, they go back, and any album that is polled and still
  /// lists one that was missing is asked for it.
  ///
  /// [services] are read while the panel is mounted: Undo stays on screen
  /// after the page that imported was closed (the Synology add page returns
  /// to its list), when this state can no longer read providers.
  static Future<void> _undoCommit(
    _UndoServices services, {
    required List<String> mediaIds,
    required String subscriptionId,
    required bool deleteSubscription,
    bool pauseSubscription = false,
    String? tookOverFrom,
    List<MediaItem> takenOver = const [],
  }) async {
    // The subscription first, or a poll in between imports the rows again.
    if (deleteSubscription) {
      await services.subscriptions.deleteById(subscriptionId);
    } else if (pauseSubscription) {
      await services.subscriptions.setActive(subscriptionId, false);
    }
    await services.deletion.deleteMultipleMedia(mediaIds);
    if ((deleteSubscription || pauseSubscription) && tookOverFrom != null) {
      // Polling alone cannot do this: an album that is paused, or cannot be
      // read here, would never get its photos back.
      await returnSynologyRows(services.media, takenOver, subscriptionId);
      await services.poller?.pollOtherAlbumsOnNas(
        tookOverFrom,
        clock.now().toUtc(),
        exceptSubscriptionId: subscriptionId,
      );
    }
  }

  _UndoServices _undoServices({bool share = false}) => (
    deletion: ref.read(mediaDeletionCoordinatorProvider),
    media: ref.read(mediaRepositoryProvider),
    subscriptions: ref.read(manifestSubscriptionRepositoryProvider),
    poller: share ? ref.read(subscriptionPollerProvider) : null,
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_tab);
    // Neither is interrupted: an import that ends while the next link is
    // read would close the page on it, and one that fails would not say so.
    final isBusy =
        state is ManifestTabFetching || state is ManifestTabCommitting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _urlController,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => isBusy ? null : _fetch(),
          decoration: InputDecoration(
            // TODO(media): l10n
            labelText: widget.urlLabel ?? 'Manifest URL',
            // TODO(media): l10n
            hintText: widget.urlHint ?? 'https://example.com/manifest.json',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            icon: const Icon(Icons.cloud_download),
            // TODO(media): l10n
            label: Text(widget.fetchLabel ?? 'Fetch'),
            onPressed: isBusy ? null : _fetch,
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _Body(
            tab: _tab,
            state: state,
            onImport: _commit,
            idleHint: widget.idleHint,
            alwaysSubscribe: widget.alwaysSubscribe,
            errorPrefix: widget.notAShareMessage == null ? null : '',
          ),
        ),
      ],
    );
  }
}

/// State-driven body of the panel — separated out so the `switch` over the
/// sealed [ManifestTabState] reads top-to-bottom in one place.
class _Body extends ConsumerWidget {
  const _Body({
    required this.tab,
    required this.state,
    required this.onImport,
    this.idleHint,
    this.alwaysSubscribe = false,
    this.errorPrefix,
  });

  final ManifestTabProvider tab;
  final ManifestTabState state;
  final Future<void> Function() onImport;
  final String? idleHint;
  final bool alwaysSubscribe;

  /// What a fetch error starts with; null keeps the manifest wording. The
  /// Synology page shows its own, localized messages bare.
  final String? errorPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    switch (state) {
      case ManifestTabIdle():
        return Align(
          alignment: Alignment.topLeft,
          // TODO(media): l10n
          child: Text(idleHint ?? 'Paste a manifest URL to begin.'),
        );
      case ManifestTabFetching():
        return const Center(child: CircularProgressIndicator());
      case ManifestTabError(
        :final url,
        :final message,
        :final unauthorized,
        :final detail,
      ):
        final uri = Uri.tryParse(url);
        final share = unauthorized && uri != null
            ? SynologyShareLink.tryParseShareLink(uri)
            : null;
        if (share != null) {
          return SynologyPasswordForm(
            tab: tab,
            url: url,
            share: share,
            subscribe: alwaysSubscribe,
            reason: detail,
          );
        }
        return Align(
          alignment: Alignment.topLeft,
          // TODO(media): l10n
          child: Text(
            '${errorPrefix ?? 'Fetch failed: '}$message',
            style: TextStyle(color: theme.colorScheme.error),
          ),
        );
      case ManifestTabShowingPreview(
        :final result,
        :final formatOverride,
        :final subscribe,
        :final pollIntervalSeconds,
      ):
        final entryCount = result.entries.length;
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ManifestPreviewPane(
                result: result,
                formatOverride: formatOverride,
                onFormatOverrideChanged: (format) {
                  ref.read(tab.notifier).changeFormatOverride(format);
                },
              ),
              const SizedBox(height: 16),
              _SubscribeRow(
                locked: alwaysSubscribe,
                subscribe: subscribe,
                pollIntervalSeconds: pollIntervalSeconds,
                onSubscribeChanged: (value) {
                  ref.read(tab.notifier).setSubscribe(value);
                },
                onPollIntervalChanged: (seconds) {
                  ref.read(tab.notifier).setPollInterval(seconds);
                },
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  icon: const Icon(Icons.cloud_upload),
                  // TODO(media): l10n, pluralization
                  label: Text(
                    'Import $entryCount entr${entryCount == 1 ? 'y' : 'ies'}',
                  ),
                  onPressed: entryCount == 0 ? null : onImport,
                ),
              ),
            ],
          ),
        );
      case ManifestTabCommitting():
        return const Center(child: CircularProgressIndicator());
    }
  }
}

/// Subscribe checkbox + (conditionally rendered) poll-interval dropdown.
///
/// Task 13: these inputs are UI placeholders that toggle state on the
/// notifier; Task 14 wires actual subscription persistence on Import.
class _SubscribeRow extends StatelessWidget {
  const _SubscribeRow({
    this.locked = false,
    required this.subscribe,
    required this.pollIntervalSeconds,
    required this.onSubscribeChanged,
    required this.onPollIntervalChanged,
  });

  /// Subscribe is always on: no switch, only the interval.
  final bool locked;
  final bool subscribe;
  final int pollIntervalSeconds;
  final ValueChanged<bool> onSubscribeChanged;
  final ValueChanged<int> onPollIntervalChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!locked)
          Row(
            children: [
              Checkbox(
                value: subscribe,
                onChanged: (value) => onSubscribeChanged(value ?? false),
              ),
              // TODO(media): l10n
              const Expanded(child: Text('Subscribe to updates')),
            ],
          ),
        if (subscribe || locked) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                // TODO(media): l10n
                Text(
                  'Poll every:',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  value: _resolvedSelection(pollIntervalSeconds),
                  onChanged: (value) {
                    if (value != null) onPollIntervalChanged(value);
                  },
                  items: _kPollIntervals
                      .map(
                        (option) => DropdownMenuItem<int>(
                          value: option.seconds,
                          child: Text(option.label(context.l10n)),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Map the persisted seconds value to the closest dropdown option so
  /// arbitrary stored values still pick a sensible item. Defaults to
  /// the 24-hour middle option when nothing matches.
  int _resolvedSelection(int seconds) {
    for (final option in _kPollIntervals) {
      if (option.seconds == seconds) return option.seconds;
    }
    return 86400;
  }
}

/// What a pending Undo needs, read while the panel is still mounted.
typedef _UndoServices = ({
  MediaDeletionCoordinator deletion,
  MediaRepository media,
  ManifestSubscriptionRepository subscriptions,
  SubscriptionPoller? poller,
});
