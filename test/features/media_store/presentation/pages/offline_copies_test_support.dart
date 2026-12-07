import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/data/offline_copies_summary_loader.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/photos_copies_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Settings that answer at once and record what the page sets.
class FakeOfflineSettings extends OfflineCopiesSettingsNotifier {
  FakeOfflineSettings(this.initial);

  final OfflineCopiesSettings initial;
  final calls = <String>[];

  @override
  OfflineCopiesSettings? build() => initial;

  @override
  Future<void> setVideos(bool on) async {
    calls.add('videos $on');
    state = (videos: on, photos: state!.photos, cellular: state!.cellular);
  }

  @override
  Future<void> setPhotos(bool on) async {
    calls.add('photos $on');
    state = (videos: state!.videos, photos: on, cellular: state!.cellular);
  }

  @override
  Future<void> switchOffAndRemove(MediaType type) async {
    await (type == MediaType.video ? setVideos(false) : setPhotos(false));
    await (await ref.read(
      offlineCopiesKeeperProvider.future,
    ))?.removeType(type);
  }

  @override
  Future<void> switchOffAndRemoveAll() async {
    await setVideos(false);
    await setPhotos(false);
    await (await ref.read(offlineCopiesKeeperProvider.future))?.removeAll();
  }

  @override
  Future<void> setCellular(bool on) async {
    calls.add('cellular $on');
    state = (videos: state!.videos, photos: state!.photos, cellular: on);
  }
}

/// Records what the page asks of the keeper.
class FakeOfflineKeeper implements OfflineCopiesKeeper {
  final calls = <String>[];

  @override
  Future<void> reconcile() async => calls.add('reconcile');

  @override
  void cancelCurrent() => calls.add('cancel');

  @override
  Future<void> removeType(MediaType type) async =>
      calls.add('remove ${type.name}');

  @override
  Future<void> removeAll() async => calls.add('removeAll');

  /// What [previewLimit] answers.
  ({int count, int bytes}) preview = (count: 0, bytes: 0);

  @override
  Future<({int count, int bytes})> previewLimit(int limit) async {
    calls.add('preview $limit');
    return preview;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A storage limit that answers at once and records what the page sets.
class FakeOfflineLimit extends OfflineCopiesLimitNotifier {
  FakeOfflineLimit(this.initial);

  final int? initial;
  final calls = <int?>[];

  @override
  Future<int?> build() async => initial;

  @override
  Future<void> set(int? bytes) async {
    calls.add(bytes);
    state = AsyncData(bytes);
  }
}

/// Records retries.
class FakeFailures implements KeptCopyFailuresRepository {
  final calls = <String>[];

  @override
  Future<void> retry(String hash) async => calls.add('retry $hash');

  @override
  Future<void> retryAll() async => calls.add('retryAll');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OfflineCopiesSummary summaryOf({
  int videosKept = 0,
  int videosWanted = 0,
  int photosKept = 0,
  int photosWanted = 0,
  int videoBytes = 0,
  int photoBytes = 0,
  int? videoCopies,
  int strayCopies = 0,
  int strayBytes = 0,
  List<KeptCopyFailure> failures = const [],
}) => OfflineCopiesSummary(
  videosKept: videosKept,
  videosWanted: videosWanted,
  photosKept: photosKept,
  photosWanted: photosWanted,
  videoBytes: videoBytes,
  photoBytes: photoBytes,
  videoCopies: videoCopies,
  strayCopies: strayCopies,
  strayBytes: strayBytes,
  failures: failures,
);

KeptCopyFailure failureOf(String hash, KeptCopyErrorKind kind) =>
    KeptCopyFailure(
      contentHash: hash,
      mediaId: 'media-$hash',
      attempts: 1,
      kind: kind,
      message: null,
      nextAttemptAt: null,
    );

/// The overrides an Offline page or row needs. Riverpod 3 does not export
/// the Override type, hence dynamic.
List<dynamic> offlineOverrides({
  required FakeOfflineSettings settings,
  OfflineCopiesSummary? summary,
  OfflineCopiesStatus status = const OfflineCopiesStatus(),
  FakeOfflineKeeper? keeper,
  FakeFailures? failures,
  Map<String, MediaItem> items = const {},
  String? store = 'Google Drive',
  FakeOfflineLimit? limit,
}) => [
  offlineCopiesSettingsProvider.overrideWith(() => settings),
  offlineCopiesLimitProvider.overrideWith(
    () => limit ?? FakeOfflineLimit(null),
  ),
  offlineCopiesSummaryProvider.overrideWith(
    (ref) => Stream.value(summary ?? summaryOf()),
  ),
  offlineCopiesStatusProvider.overrideWith((ref) => Stream.value(status)),
  offlineCopiesKeeperProvider.overrideWith(
    (ref) async => keeper ?? FakeOfflineKeeper(),
  ),
  keptCopyFailuresRepositoryProvider.overrideWithValue(
    failures ?? FakeFailures(),
  ),
  offlineFailureItemProvider.overrideWith((ref, id) async => items[id]),
  photosCopiesProvider.overrideWith(
    (ref) async =>
        (attached: store != null, store: null, group: null, label: store),
  ),
];

Widget offlineApp(List<dynamic> overrides, Widget home) => ProviderScope(
  overrides: [...overrides],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);
