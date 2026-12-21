import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as accounts;
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/lightroom/adobe_ims_auth_manager.dart';
import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/data/services/lightroom_scan_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/editing/suggestion_sitting.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/connector_suggestions_row.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The row [s] becomes, under [account] as the scan core writes it.
PreparedMedia _prepared(
  domain.PendingPhotoSuggestion s, {
  required String account,
}) => (
  item: domain.MediaItem(
    id: 'row-${s.id}',
    diveId: s.diveId,
    mediaType: domain.MediaType.photo,
    sourceType: MediaSourceType.serviceConnector,
    connectorAccountId: account,
    remoteAssetId: s.remoteAssetId,
    takenAt: s.takenAt,
    createdAt: DateTime.utc(2026, 7, 2),
    updatedAt: DateTime.utc(2026, 7, 2),
  ),
  enrichment: null,
);

class _ImmichService extends ImmichScanService {
  _ImmichService()
    : super(
        clientFor: (_) async => null,
        mediaRepository: MediaRepository(),
        diveRepository: DiveRepository(),
        enqueueUpload: (_) {},
      );

  final asked = <String>[];

  /// The assets the server no longer has.
  Set<String> gone = const {};

  /// Held open until completed, so a test can close the row mid-accept.
  Completer<void>? gate;

  @override
  Future<PreparedMedia?> prepareSuggestion({
    required accounts.ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
  }) async {
    asked.add(suggestion.id);
    await gate?.future;
    if (gone.contains(suggestion.remoteAssetId)) return null;
    return _prepared(suggestion, account: account.id);
  }
}

class _LightroomService extends LightroomScanService {
  _LightroomService()
    : super(
        api: LightroomApiClient(auth: AdobeImsAuthManager()),
        mediaRepository: MediaRepository(),
        diveRepository: DiveRepository(),
        enqueueUpload: (_) {},
      );

  final asked = <String>[];

  /// Thrown by every accept, when set.
  Exception? fail;

  @override
  Future<PreparedMedia?> prepareSuggestion({
    required accounts.ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
  }) async {
    asked.add(suggestion.id);
    if (fail case final error?) throw error;
    return _prepared(suggestion, account: account.id);
  }
}

class _Repository extends MediaRepository {
  final dismissed = <String>[];
  List<domain.PendingPhotoSuggestion> suggestions = [];
  Set<String> linked = {};

  /// No database in this widget test, so nothing ever ticks.
  @override
  Stream<void> watchMediaChanges() => const Stream.empty();

  @override
  Future<List<domain.PendingPhotoSuggestion>> getPendingSuggestionsForDive(
    String diveId,
  ) async => suggestions;

  @override
  Future<Set<String>> getConnectorRemoteAssetIds() async => linked;

  @override
  Future<void> dismissPendingSuggestion(String id) async => dismissed.add(id);

  final cleared = <String>[];

  @override
  Future<void> deleteSuggestionsForRemoteAsset(String remoteAssetId) async =>
      cleared.add(remoteAssetId);
}

accounts.ConnectedAccount _account(String id, AccountKind kind) =>
    accounts.ConnectedAccount(
      id: id,
      kind: kind,
      label: id,
      accountIdentifier: 'https://photos.example.test',
      createdAt: DateTime.utc(2026, 7, 1),
      updatedAt: DateTime.utc(2026, 7, 1),
    );

domain.PendingPhotoSuggestion _suggestion(String id, String accountId) =>
    domain.PendingPhotoSuggestion(
      id: id,
      diveId: 'd1',
      platformAssetId: 'asset-$id',
      takenAt: DateTime.utc(2026, 7, 1, 12),
      createdAt: DateTime.utc(2026, 7, 2),
      connectorAccountId: accountId,
      remoteAssetId: 'asset-$id',
    );

void main() {
  final immich = _account('im1', AccountKind.immich);
  final lightroom = _account('lr1', AccountKind.adobeLightroom);

  /// The dive's sitting with its Media card's writers, which write nothing.
  EditSession<Dive> openSitting() {
    final session = EditSession<Dive>(
      Dive(id: 'd1', dateTime: DateTime.utc(2026, 7, 1, 10)),
    );
    addTearDown(session.dispose);
    holdSittingMedia(
      session,
      SittingMediaWriters(
        writeRows: (_) async => const [],
        insertNetwork: (_) async => const [],
        unlink: (_) async {},
        replace: (_, _, _) async {},
        drainDeletes: () async {},
        enqueueUpload: (_) {},
      ),
      cardId: DiveDetailSectionId.media.name,
    );
    return session;
  }

  Future<(_ImmichService, _LightroomService, _Repository)> pump(
    WidgetTester tester,
    EditSession<Dive> session, {
    required List<domain.PendingPhotoSuggestion> suggestions,
    Set<String> linked = const {},
    Set<String> signedIn = const {'im1'},
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final immichService = _ImmichService();
    final lightroomService = _LightroomService();
    final repository = _Repository()
      ..suggestions = suggestions
      ..linked = linked;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          mediaRepositoryProvider.overrideWithValue(repository),
          immichAccountsProvider.overrideWith((ref) async => [immich]),
          immichSignedInIdsProvider.overrideWith((ref) async => signedIn),
          // Thumbnails are not under test: no client, a placeholder.
          immichAccountAdapterProvider.overrideWith(
            (ref) => throw UnimplementedError(),
          ),
          immichScanServiceProvider.overrideWithValue(immichService),
          lightroomAccountProvider.overrideWith((ref) async => lightroom),
          lightroomScanServiceProvider.overrideWithValue(lightroomService),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ConnectorSuggestionsRow(diveId: 'd1', session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (immichService, lightroomService, repository);
  }

  testWidgets('renders nothing with no suggestions', (tester) async {
    await pump(tester, openSitting(), suggestions: []);
    expect(find.text('Suggested from Immich'), findsNothing);
  });

  testWidgets('shows Immich suggestions, not Lightroom ones while Lightroom '
      'is hidden', (tester) async {
    await pump(
      tester,
      openSitting(),
      suggestions: [_suggestion('s1', 'im1'), _suggestion('s2', 'lr1')],
    );

    expect(find.text('Suggested from Immich'), findsOneWidget);
    expect(find.text('Suggested from Lightroom'), findsNothing);
    expect(find.byTooltip('Add to this dive'), findsOneWidget);
  });

  testWidgets('shows Lightroom suggestions when Lightroom is offered', (
    tester,
  ) async {
    final was = lightroomUiEnabled;
    lightroomUiEnabled = true;
    addTearDown(() => lightroomUiEnabled = was);
    final session = openSitting();
    final (_, lightroomService, _) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s2', 'lr1')],
    );

    expect(find.text('Suggested from Lightroom'), findsOneWidget);
    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pumpAndSettle();

    expect(lightroomService.asked, ['s2']);
    expect(sittingMedia(session).added.single.preview.id, 'row-s2');
  });

  testWidgets("a suggestion of an account no longer known is no one's", (
    tester,
  ) async {
    // A removed Immich account's suggestion names an account that is
    // neither Immich's nor Lightroom's: never read as a Lightroom asset.
    final was = lightroomUiEnabled;
    lightroomUiEnabled = true;
    addTearDown(() => lightroomUiEnabled = was);
    await pump(
      tester,
      openSitting(),
      suggestions: [_suggestion('s2', 'lr1'), _suggestion('s9', 'removed')],
    );

    expect(find.text('Suggested from Lightroom'), findsOneWidget);
    expect(find.byTooltip('Add to this dive'), findsOneWidget);
  });

  testWidgets('a Lightroom accept that fails says so in its own words', (
    tester,
  ) async {
    final was = lightroomUiEnabled;
    lightroomUiEnabled = true;
    addTearDown(() => lightroomUiEnabled = was);
    final session = openSitting();
    final (_, lightroomService, _) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s2', 'lr1')],
    );
    lightroomService.fail = const CloudStorageException(
      'Lightroom session expired',
    );

    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pumpAndSettle();

    expect(find.text('Lightroom session expired'), findsOneWidget);
    expect(find.textContaining('Immich'), findsNothing);
    expect(sittingMedia(session).added, isEmpty);
  });

  testWidgets('hides the suggestions of an account with no key here', (
    tester,
  ) async {
    await pump(
      tester,
      openSitting(),
      suggestions: [_suggestion('s1', 'im1')],
      signedIn: const {},
    );
    expect(find.text('Suggested from Immich'), findsNothing);
  });

  testWidgets('hides a suggestion whose asset is linked already', (
    tester,
  ) async {
    await pump(
      tester,
      openSitting(),
      suggestions: [_suggestion('s1', 'im1')],
      linked: {'asset-s1'},
    );
    expect(find.text('Suggested from Immich'), findsNothing);
  });

  testWidgets('accept holds the row in the sitting and writes nothing', (
    tester,
  ) async {
    final session = openSitting();
    final (immichService, _, repository) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s1', 'im1'), _suggestion('s3', 'im1')],
    );

    await tester.tap(find.byTooltip('Add to this dive').first);
    await tester.pumpAndSettle();

    expect(immichService.asked, ['s1']);
    expect(
      sittingMedia(session).added.single.preview.remoteAssetId,
      'asset-s1',
    );
    expect(session.changedCardIds, {DiveDetailSectionId.media.name});
    // The held card is gone; the other stays.
    expect(find.byTooltip('Add to this dive'), findsOneWidget);
    expect(repository.dismissed, isEmpty);
  });

  testWidgets("an accepted asset's suggestions go at Save, on every dive", (
    tester,
  ) async {
    final session = openSitting();
    final (_, _, repository) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s1', 'im1')],
    );

    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pumpAndSettle();
    expect(repository.cleared, isEmpty);

    await session.runHeldWrites();

    // Gone with it, they cannot come back once the photo is unlinked.
    expect(repository.cleared, ['asset-s1']);
  });

  test('a row taken out before Save keeps its suggestions', () async {
    final session = openSitting();
    final cleared = <String>[];
    clearAcceptedSuggestionsAtSave(
      session,
      connectorAccountId: 'im1',
      remoteAssetId: 'asset-s1',
      clear: (id) async => cleared.add(id),
    );

    // No row for asset-s1 is held in the sitting.
    await session.runHeldWrites();

    expect(cleared, isEmpty);
  });

  testWidgets('accepting an asset the server lost dismisses it instead', (
    tester,
  ) async {
    final session = openSitting();
    final (immichService, _, _) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s1', 'im1')],
    );
    immichService.gone = {'asset-s1'};

    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pumpAndSettle();

    expect(sittingMedia(session).added, isEmpty);
    expect(dismissedSuggestionsInSitting(session), {'s1'});
  });

  testWidgets('dismiss is held until Save', (tester) async {
    final session = openSitting();
    final (_, _, repository) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s1', 'im1')],
    );

    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();

    expect(find.text('Suggested from Immich'), findsNothing);
    expect(repository.dismissed, isEmpty);
    expect(session.changedCardIds, {DiveDetailSectionId.media.name});
  });

  test('a held dismissal writes at Save', () async {
    final session = openSitting();
    final dismissed = <String>[];
    dismissSuggestionInSitting(
      session,
      's1',
      dismiss: (id) async => dismissed.add(id),
    );
    dismissSuggestionInSitting(
      session,
      's2',
      dismiss: (id) async => dismissed.add(id),
    );

    await session.runHeldWrites();

    expect(dismissed, ['s1', 's2']);
  });

  testWidgets('an accept still running when the row closes throws nothing', (
    tester,
  ) async {
    final session = openSitting();
    final (immichService, _, repository) = await pump(
      tester,
      session,
      suggestions: [_suggestion('s1', 'im1')],
    );
    immichService.gate = Completer<void>();

    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pump();
    expect(immichService.asked, ['s1']);

    // Save locked the dive, or the diver left: the row is gone.
    await tester.pumpWidget(const SizedBox());
    immichService.gate!.complete();
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(sittingMedia(session).added.single.preview.id, 'row-s1');
    expect(repository.cleared, isEmpty);
  });

  testWidgets('a suggestion from before accounts hides once its photo is '
      'held', (tester) async {
    final was = lightroomUiEnabled;
    lightroomUiEnabled = true;
    addTearDown(() => lightroomUiEnabled = was);
    final session = openSitting();
    // Named no account; its row is prepared under the Lightroom one.
    final legacy = domain.PendingPhotoSuggestion(
      id: 'old',
      diveId: 'd1',
      platformAssetId: 'asset-old',
      takenAt: DateTime.utc(2026, 7, 1, 12),
      createdAt: DateTime.utc(2026, 7, 2),
      remoteAssetId: 'asset-old',
    );
    await pump(tester, session, suggestions: [legacy]);

    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pumpAndSettle();

    expect(
      sittingMedia(session).added.single.preview.connectorAccountId,
      'lr1',
    );
    expect(find.byTooltip('Add to this dive'), findsNothing);
  });
}
