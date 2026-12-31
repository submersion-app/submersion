import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/connector_relink_service.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';
import 'package:submersion/features/media/presentation/pages/immich_relink_page.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';

import '../support/media_widget_harness.dart';

class _FakeRelinkService extends Fake implements ConnectorRelinkService {
  final applied = <List<(String, String)>>[];
  Object? error;

  @override
  Future<int> apply(
    List<ConnectorRelink> accepted, {
    required ConnectedAccount account,
  }) async {
    applied.add([for (final r in accepted) (r.item.id, r.asset.id)]);
    if (error case final error?) throw error;
    return accepted.length;
  }
}

final _taken = DateTime.utc(2026, 7, 1, 10, 30);

final _account = ConnectedAccount(
  id: 'immich1',
  kind: AccountKind.immich,
  label: 'photos.example.com',
  accountIdentifier: 'https://photos.example.com',
  createdAt: _taken,
  updatedAt: _taken,
);

ConnectorRelink _relink(
  int n, {
  String? itemId,
  String? assetId,
  String? name,
  CaptureMatch match = CaptureMatch.same,
  bool several = false,
  Duration apart = Duration.zero,
}) {
  final fileName = name ?? 'IMG_$n.JPG';
  final takenAt = _taken.add(Duration(seconds: n));
  return ConnectorRelink(
    item: MediaItem(
      id: itemId ?? 'm$n',
      diveId: 'd1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.platformGallery,
      platformAssetId: 'g$n',
      originalFilename: fileName,
      takenAt: takenAt,
      createdAt: _taken,
      updatedAt: _taken,
    ),
    asset: ConnectorAsset(
      id: assetId ?? 'a$n',
      fileName: fileName,
      isVideo: false,
      takenAt: takenAt.add(apart),
    ),
    diveId: 'd1',
    match: match,
    several: several,
  );
}

void main() {
  late _FakeRelinkService service;

  setUp(() => service = _FakeRelinkService());

  Future<void> pump(
    WidgetTester tester,
    List<ConnectorRelink> relinks, {
    Size size = const Size(360, 740),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          connectorRelinkServiceProvider.overrideWithValue(service),
          immichThumbnailProvider.overrideWith(
            (ref, key) async => switch (key.assetId) {
              'a1' => onePixelPng(),
              'a13' => Uint8List.fromList([1, 2, 3]),
              _ => null,
            },
          ),
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MediaQuery.withClampedTextScaling(
                    minScaleFactor: textScale,
                    maxScaleFactor: textScale,
                    child: ImmichRelinkPage(
                      account: _account,
                      relinks: relinks,
                      dives: [
                        Dive(id: 'd1', diveNumber: 1482, dateTime: _taken),
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  bool? ticked(WidgetTester tester, String name) => tester
      .widget<CheckboxListTile>(
        find.ancestor(
          of: find.text(name),
          matching: find.byType(CheckboxListTile),
        ),
      )
      .value;

  testWidgets('the certain ones start ticked and are what is relinked', (
    tester,
  ) async {
    await pump(tester, [
      _relink(1),
      _relink(2),
      _relink(3, match: CaptureMatch.possible, apart: const Duration(hours: 1)),
    ]);

    expect(find.text('Same name and time (2)'), findsOneWidget);
    expect(find.text('Check these (1)'), findsOneWidget);
    expect(ticked(tester, 'IMG_1.JPG'), isTrue);
    expect(ticked(tester, 'IMG_3.JPG'), isFalse);
    // Both to the second, which may be all that differs.
    expect(find.textContaining(':30:03'), findsOneWidget);
    expect(find.textContaining(RegExp(r'On Immich: .*:30:03')), findsOneWidget);
    expect(find.textContaining('#1482'), findsNWidgets(3));

    await tester.tap(find.text('Relink 2'));
    await tester.pumpAndSettle();

    expect(service.applied, [
      [('m1', 'a1'), ('m2', 'a2')],
    ]);
    expect(find.byType(ImmichRelinkPage), findsNothing);
    expect(find.text('Relinked to Immich: 2'), findsOneWidget);
  });

  testWidgets('one of several matches at a time', (tester) async {
    await pump(tester, [
      _relink(1, itemId: 'm', several: true),
      _relink(2, itemId: 'm', several: true),
    ]);
    expect(find.textContaining('More than one match'), findsNWidgets(2));
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    await tester.tap(find.text('IMG_1.JPG'));
    await tester.pump();
    expect(ticked(tester, 'IMG_1.JPG'), isTrue);
    await tester.tap(find.text('IMG_2.JPG'));
    await tester.pump();
    expect(ticked(tester, 'IMG_1.JPG'), isFalse);
    expect(ticked(tester, 'IMG_2.JPG'), isTrue);

    await tester.tap(find.text('IMG_2.JPG'));
    await tester.pump();
    expect(ticked(tester, 'IMG_2.JPG'), isFalse);
  });

  testWidgets('ticking a pair leaves the unrelated ticks alone', (
    tester,
  ) async {
    await pump(tester, [
      _relink(1),
      _relink(2, assetId: 'shared'),
      _relink(3, assetId: 'shared', match: CaptureMatch.possible),
    ]);

    await tester.tap(find.text('IMG_3.JPG'));
    await tester.pump();

    expect(ticked(tester, 'IMG_1.JPG'), isTrue);
    // The same server photo cannot stand for two.
    expect(ticked(tester, 'IMG_2.JPG'), isFalse);
    expect(ticked(tester, 'IMG_3.JPG'), isTrue);

    await tester.tap(find.text('Relink 2'));
    await tester.pumpAndSettle();
    expect(service.applied, [
      [('m1', 'a1'), ('m3', 'shared')],
    ]);
  });

  testWidgets('a match by time alone says so', (tester) async {
    await pump(tester, [_relink(1, match: CaptureMatch.possible)]);
    expect(find.textContaining('Name or size differs'), findsOneWidget);
  });

  testWidgets('a server thumbnail that is no picture shows as a photo icon', (
    tester,
  ) async {
    await pump(tester, [_relink(13)]);
    // Decoding runs outside the test's fake clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
        matching: find.byIcon(Icons.photo_outlined),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failure is told, and the choice stays', (tester) async {
    service.error = StateError('locked');
    await pump(tester, [_relink(1)]);

    await tester.tap(find.text('Relink 1'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byType(ImmichRelinkPage), findsOneWidget);
    expect(ticked(tester, 'IMG_1.JPG'), isTrue);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  // A library moved to Immich as a whole: every photo of a long log.
  testWidgets('hundreds are built as they scroll in', (tester) async {
    await pump(tester, [for (var n = 1; n <= 900; n++) _relink(n)]);

    expect(find.text('Same name and time (900)'), findsOneWidget);
    expect(find.text('Relink 900'), findsOneWidget);
    expect(
      tester.widgetList(find.byType(CheckboxListTile)).length,
      lessThan(40),
    );
  });

  for (final (name, size, scale) in [
    ('a narrow phone with large text', const Size(320, 640), 2.0),
    ('a desktop window', const Size(1400, 900), 1.0),
  ]) {
    testWidgets('fits $name', (tester) async {
      await pump(
        tester,
        [
          _relink(1, name: '${'a very long file name ' * 6}.JPG'),
          _relink(
            2,
            match: CaptureMatch.possible,
            several: true,
            apart: const Duration(days: 1),
          ),
        ],
        size: size,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
