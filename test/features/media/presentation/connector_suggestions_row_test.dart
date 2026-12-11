import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/lightroom/adobe_ims_auth_manager.dart';
import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/data/services/lightroom_scan_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/connector_suggestions_row.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

class _RecordingScanService extends LightroomScanService {
  _RecordingScanService()
    : super(
        api: LightroomApiClient(auth: AdobeImsAuthManager()),
        mediaRepository: MediaRepository(),
        diveRepository: DiveRepository(),
        enqueueUpload: (_) {},
      );

  final confirmed = <domain.PendingPhotoSuggestion>[];

  @override
  Future<PreparedMedia?> prepareSuggestion({
    required domain.ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
    required Dive dive,
  }) async {
    confirmed.add(suggestion);
    return _prepared(account, suggestion);
  }
}

/// The row an accepted suggestion becomes, unplaced.
PreparedMedia _prepared(
  domain.ConnectedAccount account,
  domain.PendingPhotoSuggestion suggestion,
) => (
  item: domain.MediaItem(
    id: 'row-${suggestion.id}',
    diveId: suggestion.diveId,
    mediaType: domain.MediaType.photo,
    sourceType: MediaSourceType.serviceConnector,
    connectorAccountId: account.id,
    remoteAssetId: suggestion.remoteAssetId,
    takenAt: suggestion.takenAt,
    createdAt: suggestion.createdAt,
    updatedAt: suggestion.createdAt,
  ),
  enrichment: null,
);

class _RecordingImmichScanService extends ImmichScanService {
  _RecordingImmichScanService()
    : super(
        clientFor: (_) async => null,
        mediaRepository: MediaRepository(),
        diveRepository: DiveRepository(),
        enqueueUpload: (_) {},
      );

  final confirmed = <(String, domain.PendingPhotoSuggestion)>[];

  @override
  Future<PreparedMedia?> prepareSuggestion({
    required domain.ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
    required Dive dive,
  }) async {
    confirmed.add((account.id, suggestion));
    return _prepared(account, suggestion);
  }
}

/// No keychain in this widget test: no Immich thumbnails either.
class _NoKeyImmichAdapter extends ImmichAccountAdapter {
  _NoKeyImmichAdapter() : super(credentials: AccountCredentialsStore());

  @override
  Future<ImmichApiClient?> clientFor(domain.ConnectedAccount account) async =>
      null;
}

/// The roster without a database: the accounts it is given.
class _FakeAccountsRepository extends ConnectedAccountsRepository {
  _FakeAccountsRepository(this.accounts);

  final List<domain.ConnectedAccount> accounts;

  @override
  Future<domain.ConnectedAccount?> getById(String id) async =>
      accounts.where((a) => a.id == id).firstOrNull;
}

class _RecordingMediaRepository extends MediaRepository {
  final dismissed = <String>[];
  List<domain.PendingPhotoSuggestion> suggestions = [];

  /// No database in this widget test, so nothing ever ticks. Without the
  /// override the inherited implementation reaches for
  /// DatabaseService.instance.database and throws.
  @override
  Stream<void> watchMediaChanges() => const Stream.empty();

  @override
  Future<List<domain.PendingPhotoSuggestion>> getPendingSuggestionsForDive(
    String diveId,
  ) async => suggestions;

  @override
  Future<void> dismissPendingSuggestion(String id) async {
    dismissed.add(id);
    suggestions = [
      for (final s in suggestions)
        if (s.id != id) s,
    ];
  }
}

void main() {
  final account = domain.ConnectedAccount(
    id: 'acct1',
    kind: AccountKind.adobeLightroom,
    label: 'Eric',
    accountIdentifier: 'cat1',
    createdAt: DateTime.utc(2026, 7, 1),
    updatedAt: DateTime.utc(2026, 7, 1),
  );

  final immichAccount = domain.ConnectedAccount(
    id: 'immich1',
    kind: AccountKind.immich,
    label: 'photos.example.com',
    accountIdentifier: 'https://photos.example.com',
    createdAt: DateTime.utc(2026, 12, 1),
    updatedAt: DateTime.utc(2026, 12, 1),
  );

  domain.PendingPhotoSuggestion suggestion(
    String id, {
    String accountId = 'acct1',
  }) => domain.PendingPhotoSuggestion(
    id: id,
    diveId: 'd1',
    platformAssetId: 'asset-$id',
    takenAt: DateTime.utc(2026, 7, 1, 12),
    createdAt: DateTime.utc(2026, 7, 2),
    connectorAccountId: accountId,
    remoteAssetId: 'asset-$id',
  );

  late _RecordingImmichScanService immichService;
  late EditSession<Dive> session;

  Future<(_RecordingScanService, _RecordingMediaRepository)> pump(
    WidgetTester tester, {
    required List<domain.PendingPhotoSuggestion> suggestions,
    bool includeLightroom = true,
    List<domain.ConnectedAccount> immichAccounts = const [],
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service = _RecordingScanService();
    immichService = _RecordingImmichScanService();
    final repository = _RecordingMediaRepository()..suggestions = suggestions;
    session = EditSession<Dive>(
      Dive(id: 'd1', dateTime: DateTime.utc(2026, 7, 1, 10)),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          lightroomAccountProvider.overrideWith((ref) async => account),
          lightroomScanServiceProvider.overrideWithValue(service),
          immichAccountsProvider.overrideWith((ref) async => immichAccounts),
          immichScanServiceProvider.overrideWithValue(immichService),
          immichAccountAdapterProvider.overrideWithValue(_NoKeyImmichAdapter()),
          connectedAccountsRepositoryProvider.overrideWithValue(
            _FakeAccountsRepository([account, ...immichAccounts]),
          ),
          mediaRepositoryProvider.overrideWithValue(repository),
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
              child: ConnectorSuggestionsRow(
                diveId: 'd1',
                session: session,
                includeLightroom: includeLightroom,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (service, repository);
  }

  testWidgets('renders nothing with no suggestions', (tester) async {
    await pump(tester, suggestions: []);
    expect(find.text('Suggested photos'), findsNothing);
  });

  testWidgets('accept holds the photo in the sitting and hides its card', (
    tester,
  ) async {
    final (service, _) = await pump(
      tester,
      suggestions: [suggestion('s1'), suggestion('s2')],
    );
    expect(find.text('Suggested photos'), findsOneWidget);
    expect(find.byTooltip('Add to this dive'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Add to this dive').first);
    await tester.pumpAndSettle();
    expect(service.confirmed.single.id, 's1');
    // Held until Save, not written (issue #4527).
    final held = sittingMedia(session).added.single.preview;
    expect(held.remoteAssetId, 'asset-s1');
    expect(held.connectorAccountId, 'acct1');
    expect(find.byTooltip('Add to this dive'), findsOneWidget);
  });

  testWidgets('dismiss hides the card', (tester) async {
    final (_, repository) = await pump(tester, suggestions: [suggestion('s1')]);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();

    expect(repository.dismissed, ['s1']);
    expect(find.text('Suggested photos'), findsNothing);
  });

  testWidgets('accepting an Immich suggestion confirms it on the Immich '
      'account', (tester) async {
    final (lightroom, _) = await pump(
      tester,
      suggestions: [suggestion('s1', accountId: 'immich1')],
      immichAccounts: [immichAccount],
    );

    await tester.tap(find.byTooltip('Add to this dive'));
    await tester.pumpAndSettle();

    expect(lightroom.confirmed, isEmpty);
    expect(immichService.confirmed.single.$1, 'immich1');
    expect(immichService.confirmed.single.$2.id, 's1');
    expect(
      sittingMedia(session).added.single.preview.connectorAccountId,
      'immich1',
    );
  });

  testWidgets('without Lightroom it shows only the Immich suggestions', (
    tester,
  ) async {
    await pump(
      tester,
      suggestions: [
        suggestion('lr'),
        suggestion('im', accountId: 'immich1'),
      ],
      includeLightroom: false,
      immichAccounts: [immichAccount],
    );

    expect(find.text('Suggested photos'), findsOneWidget);
    expect(find.byTooltip('Add to this dive'), findsOneWidget);
  });

  testWidgets('without Lightroom and without an Immich account it renders '
      'nothing', (tester) async {
    await pump(
      tester,
      suggestions: [suggestion('lr')],
      includeLightroom: false,
    );

    expect(find.text('Suggested photos'), findsNothing);
  });
}
