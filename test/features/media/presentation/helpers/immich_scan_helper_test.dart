import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/immich_scan_helper.dart';
import 'package:submersion/features/media/presentation/pages/immich_relink_page.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

class _FakeScanService extends ImmichScanService {
  _FakeScanService()
    : super(
        clientFor: (_) async => null,
        mediaRepository: MediaRepository(),
        diveRepository: DiveRepository(),
        enqueueUpload: (_) {},
      );

  final scanned = <({String account, List<String> dives})>[];

  /// Each prepare: the account, and the dives asked for, by id.
  final prepared = <({String account, String dives})>[];
  final albumsAsked = <List<String>>[];
  final partnersAsked = <bool>[];
  final heldAsked = <List<String>>[];
  final unlinkedAsked = <Set<String>>[];
  List<ConnectorRelink> relinks = const [];
  Object? throwOnScan;

  /// A failure for one account's scans only.
  Map<String, Object> throwFor = const {};

  /// Held open until completed, so a test can close the page mid-scan.
  Completer<void>? gate;

  /// What a scan could not read, set on the summary it gives: for a sitting
  /// scan per account id, as [found].
  void Function(ConnectorScanSummary summary)? unread;
  Map<String, void Function(ConnectorScanSummary summary)> unreadFor = const {};

  /// What [prepareForDives] finds for the dives, per account id.
  Map<String, List<PreparedMedia>> found = const {};

  @override
  Future<ConnectorScanSummary> scanDives({
    required domain.ConnectedAccount account,
    required List<Dive> dives,
    List<String> albumIds = const [],
    bool includePartners = true,
  }) async {
    partnersAsked.add(includePartners);
    scanned.add((account: account.id, dives: [for (final d in dives) d.id]));
    albumsAsked.add(albumIds);
    await gate?.future;
    if (throwOnScan != null) throw throwOnScan!;
    final summary = ConnectorScanSummary()
      ..attached = 3
      ..suggested = 1
      ..skippedExisting = 2
      ..relinks = relinks;
    unread?.call(summary);
    return summary;
  }

  // One dive's prepare goes through this too.
  @override
  Future<List<PreparedMedia>> prepareForDives({
    required domain.ConnectedAccount account,
    required List<Dive> dives,
    List<String> albumIds = const [],
    bool includePartners = true,
    Iterable<MediaItem> held = const [],
    Set<String> unlinked = const {},
    ConnectorScanSummary? summary,
  }) async {
    heldAsked.add([for (final item in held) item.id]);
    unlinkedAsked.add(unlinked);
    partnersAsked.add(includePartners);
    prepared.add((
      account: account.id,
      dives: [for (final dive in dives) dive.id].join(','),
    ));
    albumsAsked.add(albumIds);
    await gate?.future;
    if (throwOnScan != null) throw throwOnScan!;
    if (summary != null) unreadFor[account.id]?.call(summary);
    if (throwFor[account.id] case final error?) throw error;
    return found[account.id] ?? const [];
  }
}

/// An account's scan choices, with no database behind them.
class _FakeState extends Fake implements ImmichConnectorState {
  _FakeState(this.albums, {this.partners = true});

  final List<String> albums;
  final bool partners;

  @override
  Future<List<String>> albumIds() async => albums;

  @override
  Future<bool> includePartners() async => partners;

  @override
  Future<void> setLastError(String? message) async =>
      lastErrorsSet.add(message);
}

/// Every last error a scan wrote, across accounts.
final List<String?> lastErrorsSet = [];

domain.ConnectedAccount _account(String id) => domain.ConnectedAccount(
  id: id,
  kind: AccountKind.immich,
  label: 'immich.example.test',
  accountIdentifier: 'https://immich.example.test',
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

MediaItem _found(String id, String assetId, {String account = 'acc-1'}) =>
    MediaItem(
      id: id,
      diveId: 'd1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: account,
      remoteAssetId: assetId,
      takenAt: DateTime.utc(2026, 7, 1, 10, 30),
      createdAt: DateTime.utc(2026, 7, 1),
      updatedAt: DateTime.utc(2026, 7, 1),
    );

void main() {
  final dives = [
    Dive(id: 'd1', dateTime: DateTime.utc(2026, 7, 1, 10)),
    Dive(id: 'd2', dateTime: DateTime.utc(2026, 7, 2, 10)),
  ];

  Future<_FakeScanService> pump(
    WidgetTester tester, {
    EditSession<Dive>? sitting,
    List<domain.ConnectedAccount> accounts = const [],
    Set<String> signedIn = const {},
    Map<String, List<String>> albums = const {},
    Set<String> withoutPartners = const {},
    List<Dive>? scanned,

    /// Scans [sitting] for these dives, as a trip's Photos card does.
    List<Dive>? sittingDives,

    /// Each read of a dive's photos.
    List<String>? photosRead,
  }) async {
    final service = _FakeScanService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          immichScanServiceProvider.overrideWithValue(service),
          if (photosRead != null)
            mediaForDiveProvider.overrideWith((ref, id) async {
              photosRead.add(id);
              return const [];
            }),
          immichAccountsProvider.overrideWith((ref) async => accounts),
          immichSignedInIdsProvider.overrideWith((ref) async => signedIn),
          immichConnectorStateProvider.overrideWith(
            (ref, id) => _FakeState(
              albums[id] ?? const [],
              partners: !withoutPartners.contains(id),
            ),
          ),
        ],
        child: MaterialApp(
          // Pinned: the assertions match English strings.
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => sitting == null
                    ? runImmichScan(
                        context,
                        ref,
                        _account('acc-1'),
                        scanned ?? dives,
                      )
                    : sittingDives == null
                    ? runImmichScanInSitting(context, ref, sitting)
                    : runImmichScanForDivesInSitting(
                        context,
                        ref,
                        sitting,
                        sittingDives,
                      ),
                child: const Text('scan'),
              ),
            ),
          ),
        ),
      ),
    );
    return service;
  }

  group('runImmichScan', () {
    testWidgets('scans the albums chosen for the account', (tester) async {
      final service = await pump(
        tester,
        albums: {
          'acc-1': ['a1', 'a2'],
        },
      );

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.albumsAsked, [
        ['a1', 'a2'],
      ]);
      expect(service.partnersAsked, [true]);
    });

    testWidgets("keeps partners' photos out when the account says so", (
      tester,
    ) async {
      final service = await pump(tester, withoutPartners: {'acc-1'});

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.partnersAsked, [false]);
    });

    testWidgets('says it is running, then shows the summary', (tester) async {
      final service = await pump(tester);
      service.gate = Completer<void>();

      await tester.tap(find.text('scan'));
      await tester.pump();
      expect(find.text('Scanning Immich...'), findsOneWidget);

      lastErrorsSet.clear();
      service.gate!.complete();
      await tester.pumpAndSettle();

      expect(service.scanned.single.account, 'acc-1');
      // A scan that reached the server clears a kept check failure.
      expect(lastErrorsSet, [null]);
      expect(service.scanned.single.dives, ['d1', 'd2']);
      expect(
        find.text('3 linked, 1 suggested, 2 already linked'),
        findsOneWidget,
      );
      expect(find.text('Scanning Immich...'), findsNothing);
    });

    testWidgets('opens the review of photos already on their dives, under '
        'the summary (issue #6293)', (tester) async {
      final photosRead = <String>[];
      final service = await pump(tester, photosRead: photosRead);
      final photos = ProviderScope.containerOf(
        tester.element(find.text('scan')),
      ).listen(mediaForDiveProvider('d1'), (_, _) {});
      addTearDown(photos.close);
      service.relinks = [
        ConnectorRelink(
          item: _found('m1', ''),
          asset: ConnectorAsset(
            id: 'a1',
            fileName: 'IMG_1.JPG',
            isVideo: false,
            takenAt: DateTime.utc(2026, 7, 1, 10, 30),
          ),
          diveId: 'd1',
          match: CaptureMatch.same,
          several: false,
        ),
      ];

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      final page = tester.widget<ImmichRelinkPage>(
        find.byType(ImmichRelinkPage),
      );
      expect(page.account.id, 'acc-1');
      expect(page.relinks, service.relinks);
      expect(find.text('Relink 1'), findsOneWidget);
      expect(
        find.text('3 linked, 1 suggested, 2 already linked'),
        findsOneWidget,
      );

      // Once reviewed, the dive shows its photos from where they are now.
      photosRead.clear();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ImmichRelinkPage), findsNothing);
      expect(photosRead, ['d1']);
    });

    testWidgets('with no dives it asked the server nothing, so a kept '
        'failure stands', (tester) async {
      await pump(tester, scanned: const []);
      lastErrorsSet.clear();

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(lastErrorsSet, isEmpty);
    });

    // Issue #6299: photos missing from albums not read are not passed over.
    testWidgets('a scan that lost the server says how many albums went '
        'unread, and keeps the check failure', (tester) async {
      final service = await pump(tester);
      service.unread = (summary) => summary
        ..albumsNotRead = 1030
        ..stoppedBy = const ImmichApiException(ImmichErrorKind.unreachable);
      lastErrorsSet.clear();

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '3 linked, 1 suggested, 2 already linked\n'
          'Scan incomplete: 1030 albums not read',
        ),
        findsOneWidget,
      );
      expect(lastErrorsSet, isEmpty);
    });

    testWidgets('one album the server failed on is told, and the server was '
        'reached', (tester) async {
      final service = await pump(tester);
      service.unread = (summary) => summary.albumsNotRead = 1;
      lastErrorsSet.clear();

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Scan incomplete: 1 album not read'),
        findsOneWidget,
      );
      expect(lastErrorsSet, [null]);
    });

    testWidgets('an album list that could not be read is told without a '
        'number', (tester) async {
      final service = await pump(tester);
      service.unread = (summary) => summary.albumListNotRead = true;

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Scan incomplete: shared albums not read'),
        findsOneWidget,
      );
    });

    testWidgets('words an Immich failure', (tester) async {
      final service = await pump(tester);
      service.throwOnScan = const ImmichApiException(
        ImmichErrorKind.keyRejected,
      );

      lastErrorsSet.clear();
      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        find.text('The server did not accept the API key'),
        findsOneWidget,
      );
      // A failed scan leaves the kept error to the next check.
      expect(lastErrorsSet, isEmpty);
    });

    testWidgets('words any other failure as a failed scan', (tester) async {
      final service = await pump(tester);
      service.throwOnScan = const ImmichNotSignedInException();

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(find.text('The last scan failed'), findsOneWidget);
    });

    // An Error, not an Exception: worded like any failure, never thrown on
    // past the scan with its running notice left up.
    testWidgets('words an Error as a failed scan', (tester) async {
      final service = await pump(tester);
      service.throwOnScan = StateError('an odd answer');

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(find.text('The last scan failed'), findsOneWidget);
      expect(find.text('Scanning Immich...'), findsNothing);
    });

    // The scan outlives the page that started it: its snackbars must not
    // touch the page's messenger once that is gone.
    for (final failing in [false, true]) {
      testWidgets('a page closed mid-scan is left alone '
          '(${failing ? 'failed' : 'finished'} scan)', (tester) async {
        final service = await pump(tester);
        service.gate = Completer<void>();
        if (failing) {
          service.throwOnScan = const ImmichApiException(
            ImmichErrorKind.unreachable,
          );
        }
        await tester.tap(find.text('scan'));
        await tester.pump();
        expect(service.scanned, hasLength(1));

        await tester.pumpWidget(const SizedBox());
        service.gate!.complete();
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('runImmichScanInSitting (issue #4527)', () {
    /// The open Media card's sitting, with writers that write nothing.
    EditSession<Dive> openSitting() {
      final session = EditSession<Dive>(dives.first);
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

    testWidgets('holds what the signed-in accounts find until Save', (
      tester,
    ) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1'},
      );
      service.found = {
        'acc-1': [(item: _found('m1', 'im1'), enrichment: null)],
        'acc-2': [(item: _found('m2', 'im2'), enrichment: null)],
      };

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      // Only the account with a key here is asked, and nothing is written.
      expect(service.prepared, [(account: 'acc-1', dives: 'd1')]);
      expect(service.scanned, isEmpty);
      expect(sittingMedia(session).added.map((a) => a.preview.remoteAssetId), [
        'im1',
      ]);
      expect(find.byType(SnackBar), findsNothing);
    });

    // Issue #6293: neither is on the dive in the database yet, or still.
    testWidgets('tells the scan what the edit adds and takes off', (
      tester,
    ) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );
      service.found = {
        'acc-1': [(item: _found('m1', 'im1'), enrichment: null)],
      };
      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();
      unlinkMediaInSitting(session, {'old'});

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.heldAsked, [
        <String>[],
        [sittingMedia(session).added.single.preview.id],
      ]);
      expect(service.unlinkedAsked.last, {'old'});
    });

    testWidgets("and of a trip's photos the edit puts on a dive", (
      tester,
    ) async {
      final session = openSitting();
      moveMediaToDiveInSitting(session, {_found('trip', 'x'): 'd1'});
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.heldAsked, [
        ['trip'],
      ]);
    });

    testWidgets('an asset two accounts see is held once', (tester) async {
      // Partners, or a shared album: both accounts find the same photo.
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1', 'acc-2'},
      );
      service.found = {
        'acc-1': [(item: _found('m1', 'shared'), enrichment: null)],
        'acc-2': [
          (item: _found('m2', 'shared', account: 'acc-2'), enrichment: null),
          (item: _found('m3', 'own', account: 'acc-2'), enrichment: null),
        ],
      };

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        [
          for (final a in sittingMedia(session).added)
            (a.preview.connectorAccountId, a.preview.remoteAssetId),
        ],
        [('acc-1', 'shared'), ('acc-2', 'own')],
      );
    });

    testWidgets("one account's failure keeps the others' photos", (
      tester,
    ) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1', 'acc-2'},
      );
      service
        ..throwFor = {
          'acc-1': const ImmichApiException(
            ImmichErrorKind.status,
            statusCode: 502,
          ),
        }
        ..found = {
          'acc-2': [
            (item: _found('m2', 'im2', account: 'acc-2'), enrichment: null),
          ],
        };

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(sittingMedia(session).added.map((a) => a.preview.remoteAssetId), [
        'im2',
      ]);
      expect(find.text('The server answered with error 502'), findsOneWidget);
    });

    testWidgets("an Error in one account keeps the others' photos", (
      tester,
    ) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1', 'acc-2'},
      );
      service
        ..throwFor = {'acc-1': StateError('an odd answer')}
        ..found = {
          'acc-2': [
            (item: _found('m2', 'im2', account: 'acc-2'), enrichment: null),
          ],
        };

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.prepared.map((p) => p.account), ['acc-1', 'acc-2']);
      expect(sittingMedia(session).added.map((a) => a.preview.remoteAssetId), [
        'im2',
      ]);
      expect(find.text('The last scan failed'), findsOneWidget);
    });

    testWidgets('reads only the albums chosen for the account', (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
        albums: {
          'acc-1': ['trip-album'],
        },
      );

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.albumsAsked, [
        ['trip-album'],
      ]);
    });

    testWidgets('finding nothing says so and holds nothing', (tester) async {
      final session = openSitting();
      await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(sittingMedia(session).added, isEmpty);
      expect(find.text('No new photos found near this dive'), findsOneWidget);
    });

    // Issue #6299.
    testWidgets('photos found by a scan that missed albums are held, and the '
        'albums told, over every account', (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1', 'acc-2'},
      );
      service
        ..found = {
          'acc-1': [(item: _found('m1', 'im1'), enrichment: null)],
        }
        ..unreadFor = {
          'acc-1': (summary) => summary.albumsNotRead = 2,
          'acc-2': (summary) => summary.albumsNotRead = 3,
        };

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(sittingMedia(session).added.map((a) => a.preview.remoteAssetId), [
        'im1',
      ]);
      expect(find.text('Scan incomplete: 5 albums not read'), findsOneWidget);
    });

    testWidgets('finding nothing with albums missed says both', (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );
      service.unreadFor = {'acc-1': (summary) => summary.albumsNotRead = 2};

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No new photos found near this dive\n'
          'Scan incomplete: 2 albums not read',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an account that failed is told as its failure, with what '
        'another missed', (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1', 'acc-2'},
      );
      service
        ..throwFor = {
          'acc-1': const ImmichApiException(ImmichErrorKind.unreachable),
        }
        ..unreadFor = {
          'acc-1': (summary) => summary.albumsNotRead = 7,
          'acc-2': (summary) => summary.albumsNotRead = 2,
        };

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The server could not be reached\n'
          'Scan incomplete: 2 albums not read',
        ),
        findsOneWidget,
      );
    });

    testWidgets('words a failure and holds nothing', (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );
      service.throwOnScan = const ImmichApiException(
        ImmichErrorKind.status,
        statusCode: 502,
      );

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(sittingMedia(session).added, isEmpty);
      expect(find.text('The server answered with error 502'), findsOneWidget);
    });

    testWidgets('a sitting that ended during the scan holds nothing', (
      tester,
    ) async {
      final session = EditSession<Dive>(dives.first);
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );
      service.found = {
        'acc-1': [(item: _found('m1', 'im1'), enrichment: null)],
      };
      session.dispose();

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.prepared, hasLength(1));
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets("a trip's dives are read and matched together", (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
        sittingDives: dives,
      );

      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();

      expect(service.prepared, [(account: 'acc-1', dives: 'd1,d2')]);
    });

    testWidgets('a page closed between two accounts is left alone', (
      tester,
    ) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1'), _account('acc-2')],
        signedIn: {'acc-1', 'acc-2'},
      );
      service
        ..gate = Completer<void>()
        ..found = {
          'acc-2': [
            (item: _found('m2', 'im2', account: 'acc-2'), enrichment: null),
          ],
        };

      await tester.tap(find.text('scan'));
      await tester.pump();
      await tester.pump();
      expect(service.prepared, hasLength(1));

      // The second account's scan runs after the page that started it is
      // gone, with nothing read through its ref.
      await tester.pumpWidget(const SizedBox());
      service.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(service.prepared.map((p) => p.account), ['acc-1', 'acc-2']);
      expect(sittingMedia(session).added.map((a) => a.preview.remoteAssetId), [
        'im2',
      ]);
    });

    testWidgets('a page closed mid-scan is left alone', (tester) async {
      final session = openSitting();
      final service = await pump(
        tester,
        sitting: session,
        accounts: [_account('acc-1')],
        signedIn: {'acc-1'},
      );
      service.gate = Completer<void>();

      await tester.tap(find.text('scan'));
      await tester.pump();
      await tester.pump();
      expect(service.prepared, hasLength(1));

      await tester.pumpWidget(const SizedBox());
      service.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
