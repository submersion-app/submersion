import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media/presentation/widgets/unavailable_media_placeholder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_header_card_editor.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../media/presentation/support/capturing_media_repository.dart';
import '../../../media/presentation/support/media_widget_harness.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

/// Serves a picture for every photo but those in [broken].
class _SomeBroken extends FakeLocalFileResolver
    implements UncheckedThumbnailResolver {
  _SomeBroken(this.broken, this.slow) : super(BytesData(bytes: onePixelPng()));

  final Set<String> broken;

  /// Photos still on their way from cloud storage.
  final Set<String> slow;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      broken.contains(item.id)
      ? const UnavailableData(kind: UnavailableKind.notFound)
      : slow.contains(item.id)
      ? const UnavailableData(kind: UnavailableKind.stillFetching)
      : data;

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);

  /// Items whose thumbnail was asked for without a look at the original.
  final List<String> unchecked = [];

  @override
  Future<MediaSourceData> resolveThumbnailUnchecked(
    MediaItem item, {
    required Size target,
  }) {
    unchecked.add(item.id);
    return resolve(item);
  }
}

/// The photo a trip's locked header picks for itself while no cover is
/// chosen (issue #6062).
void main() {
  final at = DateTime.utc(2027, 3, 6);
  final trip = Trip(
    id: 't1',
    name: 'Bonaire 2027',
    startDate: at,
    endDate: at.add(const Duration(days: 6)),
    tripType: TripType.shore,
    location: 'Kralendijk',
    createdAt: at,
    updatedAt: at,
  );
  MediaItem photo(String id) => testMediaItem(id: id, diveId: 'd1');
  MediaItem clip(String id) =>
      testMediaItem(id: id, diveId: 'd1', mediaType: MediaType.video);
  final three = [photo('a'), photo('b'), photo('c')];
  final viewer = StateProvider<String>((ref) => 'ann');
  late CapturingMediaRepository repository;
  late _SomeBroken resolver;
  setUp(() => repository = CapturingMediaRepository());

  Future<void> pump(
    WidgetTester tester, {
    String? chosenId,
    Future<MediaItem?>? chosen,
    List<MediaItem> automatic = const [],
    Map<String, List<MediaItem>> othersSee = const {},
    bool on = true,
    Set<String> broken = const {},
    Set<String> slow = const {},
  }) async {
    resolver = _SomeBroken(broken, slow);
    // Not mediaTestApp: it installs a registry of its own, whose resolver
    // serves every photo alike.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          autoTripCoverProvider.overrideWithValue(on),
          coverMediaProvider.overrideWith(
            (ref, key) => chosen ?? Future.value(),
          ),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => ref.watch(viewer),
          ),
          automaticTripCoversProvider.overrideWith((ref, id) async {
            final who = await ref.watch(validatedCurrentDiverIdProvider.future);
            return othersSee[who] ?? automatic;
          }),
          mediaRepositoryProvider.overrideWithValue(repository),
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({MediaSourceType.localFile: resolver}),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TripHeaderRows(trip: trip.copyWith(coverMediaId: chosenId)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String? shown(WidgetTester tester) {
    final band = find.byType(CoverBand);
    return band.evaluate().isEmpty
        ? null
        : tester.widget<CoverBand>(band).item.id;
  }

  final card = find.byKey(TripHeaderRows.coverCardKey);

  testWidgets('no chosen cover shows the automatic photo', (tester) async {
    await pump(tester, automatic: three);
    expect(shown(tester), 'a');
    expect(
      find.descendant(of: card, matching: find.text('Bonaire 2027')),
      findsOneWidget,
    );
  });

  testWidgets('a chosen cover wins', (tester) async {
    await pump(
      tester,
      chosenId: 'mine',
      chosen: Future.value(photo('mine')),
      automatic: three,
    );
    expect(shown(tester), 'mine');
  });

  testWidgets('a chosen cover that no longer qualifies gives way to the '
      'automatic one', (tester) async {
    await pump(tester, chosenId: 'gone', automatic: three);
    expect(shown(tester), 'a');
  });

  testWidgets('nothing automatic shows while the chosen cover is read', (
    tester,
  ) async {
    final reading = Completer<MediaItem?>();
    await pump(
      tester,
      chosenId: 'mine',
      chosen: reading.future,
      automatic: three,
    );
    expect(shown(tester), isNull);
    reading.complete(photo('mine'));
    await tester.pumpAndSettle();
    expect(shown(tester), 'mine');
  });

  testWidgets('with the setting off the header is as before', (tester) async {
    await pump(tester, automatic: three, on: false);
    expect(card, findsNothing);
    expect(find.text('Kralendijk'), findsOneWidget);
  });

  testWidgets('with the setting off a chosen cover still shows', (
    tester,
  ) async {
    await pump(
      tester,
      chosenId: 'mine',
      chosen: Future.value(photo('mine')),
      on: false,
    );
    expect(shown(tester), 'mine');
  });

  testWidgets('a trip with no photos is as before', (tester) async {
    await pump(tester);
    expect(card, findsNothing);
    expect(find.text('Kralendijk'), findsOneWidget);
  });

  testWidgets('a photo that cannot be drawn gives way to the next', (
    tester,
  ) async {
    await pump(tester, automatic: three, broken: {'a'});
    expect(shown(tester), 'b');
  });

  testWidgets('a slow download never shows the placeholder, and draws once '
      'it is here', (tester) async {
    final slow = {'a'};
    await pump(tester, automatic: three, slow: slow);
    expect(shown(tester), 'a');
    expect(find.byType(UnavailableMediaPlaceholder), findsNothing);
    expect(find.byType(Image), findsNothing);

    slow.clear();
    await tester.pump(MediaItemView.slowFetchRetryDelay);
    await tester.pumpAndSettle();
    expect(shown(tester), 'a');
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a chosen cover still downloading keeps its placeholder', (
    tester,
  ) async {
    await pump(
      tester,
      chosenId: 'mine',
      chosen: Future.value(photo('mine')),
      slow: {'mine'},
    );
    expect(shown(tester), 'mine');
    expect(find.byType(UnavailableMediaPlaceholder), findsOneWidget);
  });

  testWidgets('after three failures the header has no band and no gap', (
    tester,
  ) async {
    await pump(tester);
    final before = tester.getRect(find.byType(TripHeaderRows));
    await tester.pumpWidget(const SizedBox.shrink());

    await pump(tester, automatic: three, broken: {'a', 'b', 'c'});
    expect(card, findsNothing);
    expect(tester.getRect(find.byType(TripHeaderRows)), before);
  });

  // Writing down a missing original syncs, and only looking at a trip must
  // not. A cover the diver chose still writes it, as any photo does.
  testWidgets('a missing automatic photo writes nothing', (tester) async {
    await pump(tester, automatic: three, broken: {'a'});
    expect(shown(tester), 'b');
    expect(repository.writes, isEmpty);
  });

  testWidgets('a missing chosen cover is written down', (tester) async {
    await pump(
      tester,
      chosenId: 'mine',
      chosen: Future.value(photo('mine')),
      broken: {'mine'},
    );
    expect(repository.writes, [(id: 'mine', isOrphaned: true)]);
  });

  // A video's cached poster is drawn without its file, and the resolver
  // then looks for the file and writes down what it finds.
  testWidgets('an automatic video asks for no look at its file', (
    tester,
  ) async {
    await pump(tester, automatic: [clip('v')]);
    expect(shown(tester), 'v');
    expect(resolver.unchecked, ['v']);
  });

  testWidgets('a chosen video is looked at as any other', (tester) async {
    await pump(tester, chosenId: 'v', chosen: Future.value(clip('v')));
    expect(shown(tester), 'v');
    expect(resolver.unchecked, isEmpty);
  });

  // Each profile sees its own photos of a shared trip, so one's missing
  // files say nothing about another's.
  testWidgets('one profile\'s failures leave another its photo', (
    tester,
  ) async {
    await pump(
      tester,
      automatic: three,
      othersSee: {
        'ben': [photo('d')],
      },
      broken: {'a', 'b', 'c'},
    );
    expect(shown(tester), isNull);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TripHeaderRows)),
    );
    container.read(viewer.notifier).state = 'ben';
    await tester.pumpAndSettle();
    expect(shown(tester), 'd');

    container.read(viewer.notifier).state = 'ann';
    await tester.pumpAndSettle();
    expect(shown(tester), isNull);
  });

  testWidgets('a chosen cover that cannot be drawn keeps its placeholder', (
    tester,
  ) async {
    await pump(
      tester,
      chosenId: 'mine',
      chosen: Future.value(photo('mine')),
      automatic: three,
      broken: {'mine'},
    );
    expect(shown(tester), 'mine');
  });
}
