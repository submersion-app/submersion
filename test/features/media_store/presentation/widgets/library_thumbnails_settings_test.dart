import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/features/media_store/data/library_copy_removal.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_copy_removal_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/photos_copies_provider.dart';
import 'package:submersion/features/media_store/presentation/widgets/library_thumbnails_settings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Keeps the switch in memory; [failure] refuses the next writes.
class _Policy extends LibraryThumbnailsPolicy {
  _Policy(PhotoLibraryKind? library, {this.on = false})
    : kind = library,
      super(library: library);

  final PhotoLibraryKind? kind;
  bool on;
  Object? failure;
  Completer<void>? hold;
  final writes = <(PhotoLibraryKind, bool)>[];

  @override
  Future<LibraryThumbnailRule> rule() async => LibraryThumbnailRule(
    apple: on && kind == PhotoLibraryKind.apple,
    android: on && kind == PhotoLibraryKind.android,
    deviceId: 'me',
    library: kind,
  );

  @override
  Future<void> set(PhotoLibraryKind kind, bool value) async {
    writes.add((kind, value));
    await hold?.future;
    if (failure case final f?) throw f;
    on = value;
  }
}

class _Removal implements LibraryCopyRemoval {
  _Removal(this.answer);

  final FullCopiesLeft answer;
  Object? failure;
  Object? countFailure;
  bool outdated = false;
  final started = <RemovalOffer>[];
  int get starts => started.length;
  int stops = 0;
  int declines = 0;

  @override
  Future<FullCopiesLeft> left() async {
    if (countFailure case final f?) throw f;
    return answer;
  }

  @override
  Future<int?> start(RemovalOffer offered) async {
    started.add(offered);
    if (failure case final f?) throw f;
    return outdated ? null : answer.count;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> decline() async {
    declines++;
    if (failure case final f?) throw f;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

const _switch = Key('media-library-thumbnails');
const _row = Key('media-library-full-copies');
const _gb = 1024 * 1024 * 1024;

/// The "only keep thumbnails" switch and its offer to remove the full
/// copies already in the store (issue #5815).
void main() {
  late _Policy policy;
  late _Removal removal;

  Future<void> pump(
    WidgetTester tester, {
    PhotoLibraryKind? library = PhotoLibraryKind.apple,
    bool on = false,
    FullCopiesLeft left = const FullCopiesLeft(),
    String? account = 'Dropbox',
    String accountStore = 's1',
    bool canWrite = true,
    double width = 400,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    policy = _Policy(library, on: on);
    removal = _Removal(left);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          photoLibraryKindProvider.overrideWithValue(library),
          deviceCapabilitiesProvider.overrideWithValue(
            canWrite ? currentDeviceCapabilities() : DeviceCapabilities.web,
          ),
          libraryThumbnailsPolicyProvider.overrideWithValue(policy),
          libraryThumbnailRuleProvider.overrideWith((ref) => policy.rule()),
          libraryCopyRemovalProvider.overrideWithValue(removal),
          libraryFullCopiesProvider.overrideWithValue(left),
          photosCopiesProvider.overrideWith(
            (ref) async => (
              attached: true,
              store: (
                id: accountStore,
                providerType: 'dropbox',
                displayHint: '',
                lastSweepAt: null,
                accountId: null,
              ),
              group: null,
              label: account,
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: LibraryThumbnailsSettings()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool shown(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byKey(_switch)).value;

  final terms = (storeId: 's1', switchedAt: DateTime(2026, 7));
  final some = FullCopiesLeft(
    count: 2168,
    bytes: 14 * _gb,
    terms: terms,
    copies: const [LibraryFullCopy(mediaId: 'a', contentHash: 'aa', bytes: 1)],
  );

  testWidgets('speaks of Apple Photos on an Apple device', (tester) async {
    await pump(tester);
    expect(
      find.text('Only keep thumbnails of Apple Photos items'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Your other Apple devices find them there'),
      findsOneWidget,
    );
    expect(shown(tester), isFalse);
  });

  testWidgets('speaks of the phone and Google Photos on Android', (
    tester,
  ) async {
    await pump(tester, library: PhotoLibraryKind.android);
    expect(
      find.text("Only keep thumbnails of photos from this phone's library"),
      findsOneWidget,
    );
    expect(
      find.textContaining('If Google Photos frees up space'),
      findsOneWidget,
    );
  });

  testWidgets('is not there without a photo library', (tester) async {
    await pump(tester, library: null);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('is not there where media cannot be uploaded', (tester) async {
    await pump(tester, canWrite: false);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('turning it on saves, and asks nothing with no copies', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(_switch));
    await tester.pumpAndSettle();
    expect(policy.writes, [(PhotoLibraryKind.apple, true)]);
    expect(shown(tester), isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(_row), findsNothing);
  });

  testWidgets('turning it on offers the copies; keeping them removes none', (
    tester,
  ) async {
    await pump(tester, left: some);
    expect(find.byKey(_row), findsNothing, reason: 'the switch is off');
    await tester.tap(find.byKey(_switch));
    await tester.pumpAndSettle();
    expect(find.text('Remove full copies from Dropbox?'), findsOneWidget);
    expect(
      find.textContaining('Up to 2,168 photos and videos, about 14 GB.'),
      findsOneWidget,
    );
    expect(
      find.textContaining("can't check that iCloud Photos is on"),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep them'));
    await tester.pumpAndSettle();
    expect(removal.starts, 0);
    expect(removal.declines, 1, reason: 'no cleanup may remove them later');
    expect(shown(tester), isTrue);
    expect(find.byKey(_row), findsOneWidget);
  });

  testWidgets('Remove copies starts the removal', (tester) async {
    await pump(tester, on: true, left: some);
    await tester.tap(find.byKey(_row));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove copies'));
    await tester.pumpAndSettle();
    expect(removal.started, [
      (terms: terms, copies: some.copies),
    ], reason: 'a yes to what was asked');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('an answer to an offer that no longer stands says so', (
    tester,
  ) async {
    await pump(tester, on: true, left: some);
    removal.outdated = true;
    await tester.tap(find.byKey(_row));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove copies'));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't start removing the copies. Try again."),
      findsOneWidget,
    );
  });

  testWidgets('never names the account of another store', (tester) async {
    await pump(tester, on: true, left: some, accountStore: 's2');
    await tester.tap(find.byKey(_row));
    await tester.pumpAndSettle();
    expect(find.text('Remove full copies?'), findsOneWidget);
  });

  testWidgets('a removal that cannot start says so', (tester) async {
    await pump(tester, on: true, left: some);
    removal.failure = StateError('locked');
    await tester.tap(find.byKey(_row));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove copies'));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't start removing the copies. Try again."),
      findsOneWidget,
    );
  });

  testWidgets('the Android dialog speaks of the phone', (tester) async {
    await pump(
      tester,
      library: PhotoLibraryKind.android,
      on: true,
      left: some,
      account: null,
    );
    await tester.tap(find.byKey(_row));
    await tester.pumpAndSettle();
    expect(find.text('Remove full copies?'), findsOneWidget);
    expect(
      find.textContaining('nothing is deleted from this phone'),
      findsOneWidget,
    );
    expect(
      find.textContaining("can't check that Google Photos has backed"),
      findsOneWidget,
    );
  });

  testWidgets('a failed save puts the switch back and says so', (tester) async {
    await pump(tester, left: some);
    policy.failure = StateError('locked');
    await tester.tap(find.byKey(_switch));
    await tester.pumpAndSettle();
    expect(shown(tester), isFalse);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text("Couldn't save this setting. Try again."), findsOneWidget);
  });

  testWidgets('keeping the copies works though it cannot be noted', (
    tester,
  ) async {
    await pump(tester, on: true, left: some);
    removal.failure = StateError('locked');
    await tester.tap(find.byKey(_row));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep them'));
    await tester.pumpAndSettle();
    expect(removal.declines, 1);
    expect(removal.starts, 0);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(_row), findsOneWidget);
  });

  testWidgets('copies that cannot be counted leave the switch saved', (
    tester,
  ) async {
    await pump(tester, left: some);
    removal.countFailure = StateError('locked');
    await tester.tap(find.byKey(_switch));
    await tester.pumpAndSettle();
    expect(shown(tester), isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(_row), findsOneWidget);
  });

  testWidgets('it holds still while its value saves', (tester) async {
    await pump(tester);
    policy.hold = Completer();
    await tester.tap(find.byKey(_switch));
    await tester.pump();
    expect(shown(tester), isTrue);
    expect(
      tester.widget<SwitchListTile>(find.byKey(_switch)).onChanged,
      isNull,
    );
    policy.hold!.complete();
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byKey(_switch)).onChanged,
      isNotNull,
    );
  });

  testWidgets('leaving the page while it saves neither throws nor is lost', (
    tester,
  ) async {
    await pump(tester, left: some);
    final hold = policy.hold = Completer();
    await tester.tap(find.byKey(_switch));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    hold.complete();
    await tester.pumpAndSettle();
    expect(policy.on, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning it off stops the removals and says what is next', (
    tester,
  ) async {
    await pump(tester, on: true, left: some);
    await tester.tap(find.byKey(_switch));
    await tester.pumpAndSettle();
    expect(policy.writes, [(PhotoLibraryKind.apple, false)]);
    expect(removal.stops, 1);
    expect(
      find.text(
        'Nothing is uploaded now. For full copies, use '
        '"Upload everything already attached".',
      ),
      findsOneWidget,
    );
    expect(find.byKey(_row), findsNothing);
  });

  group('the row', () {
    testWidgets('is not there with nothing to remove', (tester) async {
      await pump(tester, on: true);
      expect(find.byKey(_row), findsNothing);
    });

    testWidgets('counts one item', (tester) async {
      await pump(
        tester,
        on: true,
        left: const FullCopiesLeft(count: 1, bytes: 5 * 1024 * 1024),
      );
      expect(find.text('Up to 1 item, about 5.0 MB'), findsOneWidget);
    });

    testWidgets('counts down while removing, and cannot be tapped', (
      tester,
    ) async {
      await pump(
        tester,
        on: true,
        left: const FullCopiesLeft(count: 2168, bytes: _gb, removing: 2168),
      );
      expect(find.text('2,168 to go'), findsOneWidget);
      expect(tester.widget<ListTile>(find.byKey(_row)).onTap, isNull);
    });

    testWidgets('says how many stay and why', (tester) async {
      await pump(
        tester,
        on: true,
        left: const FullCopiesLeft(
          count: 41,
          bytes: _gb,
          notFound: 38,
          noAccess: 1,
          changed: 2,
        ),
      );
      expect(
        find.textContaining(
          "38 full copies stay: not found in this device's library.",
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          "1 full copy stays: Submersion can't see this device's whole",
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          '2 full copies stay: the photos changed after they were uploaded.',
        ),
        findsOneWidget,
      );
    });
  });

  for (final (width, scale) in [(320.0, 2.0), (1200.0, 1.0)]) {
    testWidgets('fits $width wide at text size $scale', (tester) async {
      await pump(
        tester,
        on: true,
        width: width,
        textScale: scale,
        account: 'dive-media-of-the-whole-family @ storage.example.com',
        left: const FullCopiesLeft(
          count: 21680,
          bytes: 900 * _gb,
          notFound: 1380,
          noAccess: 20,
          changed: 1200,
        ),
      );
      await tester.ensureVisible(find.byKey(_row));
      await tester.tap(find.byKey(_row));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
