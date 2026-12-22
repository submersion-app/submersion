import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_deco_status_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/deco_stop_reserve.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The card keeps one height through the dive (issue #5217): its stop chips
/// follow the cursor, and a card that grew and shrank with them moved the
/// thumbnails below it under a sweeping finger.
const _comp = TissueCompartment(
  compartmentNumber: 1,
  halfTimeN2: 4.0,
  halfTimeHe: 1.51,
  mValueAN2: 1.2599,
  mValueBN2: 0.5050,
  mValueAHe: 1.7424,
  mValueBHe: 0.4245,
);

const _fourStops = [
  DecoStop(depthMeters: 12, durationSeconds: 120),
  DecoStop(depthMeters: 9, durationSeconds: 120),
  DecoStop(depthMeters: 6, durationSeconds: 180),
  DecoStop(depthMeters: 3, durationSeconds: 300),
];

DecoStatus _status(List<DecoStop> stops) => DecoStatus(
  compartments: const [_comp],
  ndlSeconds: stops.isEmpty ? 240 : -1,
  ceilingMeters: stops.isEmpty ? 0 : 8.7,
  ttsSeconds: stops.isEmpty ? 60 : 840,
  gfLow: 0.3,
  gfHigh: 0.7,
  decoStops: stops,
  currentDepthMeters: 22,
  ambientPressureBar: 3.2,
);

Widget _card(
  DecoStatus status, {
  List<DecoStatus> diveStatuses = const [],
  AppSettings settings = const AppSettings(),
  MediaQueryData Function(MediaQueryData media)? media,
  double? labelSize,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier(settings)),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: labelSize == null
          ? null
          : ThemeData(
              textTheme: TextTheme(labelSmall: TextStyle(fontSize: labelSize)),
            ),
      builder: media == null
          ? null
          : (context, child) =>
                MediaQuery(data: media(MediaQuery.of(context)), child: child!),
      home: Scaffold(
        // Unbounded height, as on the detail page, so the card is as tall
        // as its content.
        body: SingleChildScrollView(
          // Phone-narrow, so four stop chips wrap onto more lines.
          child: SizedBox(
            width: 260,
            child: CompactDecoStatusCard(
              status: status,
              diveStatuses: diveStatuses,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  Future<double> cardHeight(WidgetTester tester, Widget card) async {
    await tester.pumpWidget(card);
    return tester.getSize(find.byType(CompactDecoStatusCard)).height;
  }

  /// The card's height at each moment of a dive with no stops, four short
  /// chips and three long ones, built by [card]. One value: it never moved.
  Future<Set<double>> heightsAcross(
    WidgetTester tester,
    Widget Function(DecoStatus status, List<DecoStatus> statuses) card,
  ) async {
    const short = [
      DecoStop(depthMeters: 6, durationSeconds: 60),
      DecoStop(depthMeters: 5, durationSeconds: 60),
      DecoStop(depthMeters: 4, durationSeconds: 60),
      DecoStop(depthMeters: 3, durationSeconds: 60),
    ];
    const long = [
      DecoStop(depthMeters: 21, durationSeconds: 1020),
      DecoStop(depthMeters: 18, durationSeconds: 1080),
      DecoStop(depthMeters: 15, durationSeconds: 1140),
    ];
    final statuses = [_status(const []), _status(short), _status(long)];
    return {
      for (final status in statuses)
        await cardHeight(tester, card(status, statuses)),
    };
  }

  group('distinctDecoStopLists', () {
    test('is each different stop list once, in order', () {
      final statuses = [
        _status(const []),
        _status(_fourStops),
        _status(_fourStops.sublist(2)),
        _status(_fourStops),
      ];
      expect(distinctDecoStopLists(statuses), [
        _fourStops,
        _fourStops.sublist(2),
      ]);
    });

    test('scans a dive once, however often the card rebuilds', () {
      final statuses = _CountingList([_status(const []), _status(_fourStops)]);
      expect(distinctDecoStopLists(statuses), [_fourStops]);
      final scans = statuses.reads;
      expect(distinctDecoStopLists(statuses), [_fourStops]);
      expect(statuses.reads, scans, reason: 'a cursor move must not rescan');
    });

    test('is empty for a dive with no stops', () {
      expect(distinctDecoStopLists([_status(const [])]), isEmpty);
    });
  });

  group('wrapHeight', () {
    test('wraps a child that would overrun the width onto a new line', () {
      // 40 + 4 + 40 fits in 90; a third 40 does not.
      expect(
        wrapHeight(
          const [Size(40, 10), Size(40, 10), Size(40, 10)],
          maxWidth: 90,
          spacing: 4,
          runSpacing: 4,
        ),
        10 + 4 + 10,
      );
    });

    test('fewer, wider children can need more lines than more narrow ones', () {
      final narrow = wrapHeight(
        List.filled(4, const Size(40, 10)),
        maxWidth: 100,
        spacing: 4,
      );
      final wide = wrapHeight(
        List.filled(3, const Size(70, 10)),
        maxWidth: 100,
        spacing: 4,
      );
      expect(narrow, 20, reason: 'two lines of two');
      expect(wide, 30, reason: 'a line each');
    });

    test('a line is as tall as its tallest child', () {
      expect(
        wrapHeight(
          const [Size(10, 16), Size(10, 20), Size(100, 12)],
          maxWidth: 100,
          spacing: 4,
          runSpacing: 4,
        ),
        20 + 4 + 12,
      );
    });

    test('a child wider than the line still takes a line of its own', () {
      expect(wrapHeight(const [Size(150, 10)], maxWidth: 100), 10);
      expect(wrapHeight(const [], maxWidth: 100), 0);
    });
  });

  group('CompactDecoStatusCard diveStatuses', () {
    testWidgets('a no-deco moment is as tall as the dive\'s deco moment', (
      tester,
    ) async {
      final atDeco = await cardHeight(
        tester,
        _card(_status(_fourStops), diveStatuses: [_status(_fourStops)]),
      );
      final beforeDeco = await cardHeight(
        tester,
        _card(_status(const []), diveStatuses: [_status(_fourStops)]),
      );
      final unreserved = await cardHeight(tester, _card(_status(const [])));

      expect(beforeDeco, atDeco);
      expect(
        unreserved,
        lessThan(atDeco),
        reason: 'the stops must take room the reserve now holds',
      );
    });

    testWidgets('every moment is as tall, whichever list wraps most', (
      tester,
    ) async {
      // Four short chips pack two to a line; three long ones take a line
      // each. More characters is not more lines.
      final heights = await heightsAcross(tester, (status, statuses) {
        return _card(status, diveStatuses: statuses);
      });
      expect(heights, hasLength(1), reason: '$heights');
    });

    // Text renders with what the device asks for, so the reserve has to be
    // measured the same way or the deco moment outgrows it.
    testWidgets('every moment is as tall with Bold Text and wider letter '
        'spacing', (tester) async {
      final heights = await heightsAcross(tester, (status, statuses) {
        return _card(
          status,
          diveStatuses: statuses,
          // copyWith does not carry the spacing overrides.
          media: (media) => MediaQueryData(
            size: media.size,
            devicePixelRatio: media.devicePixelRatio,
            boldText: true,
            letterSpacingOverride: 3,
          ),
        );
      });
      expect(heights, hasLength(1), reason: '$heights');
    });

    testWidgets('every moment is as tall when a chip wraps inside itself', (
      tester,
    ) async {
      // At triple size the gradient factor chip is wider than the row, so
      // its text wraps onto two lines inside the chip at every moment. The
      // header row overflows at this size in the wide test font; that is
      // not what this measures.
      final original = FlutterError.onError;
      addTearDown(() => FlutterError.onError = original);
      FlutterError.onError = (details) {
        if (details.toString().contains('overflowed')) return;
        original?.call(details);
      };
      final heights = await heightsAcross(tester, (status, statuses) {
        return _card(
          status,
          diveStatuses: statuses,
          media: (media) =>
              media.copyWith(textScaler: const TextScaler.linear(3)),
        );
      });
      expect(heights, hasLength(1), reason: '$heights');
    });

    testWidgets('every moment is as tall again after the text style changes', (
      tester,
    ) async {
      // A theme with another font or size must not reuse the heights the
      // card measured for the last one.
      for (final size in [10.0, 14.0]) {
        final heights = await heightsAcross(tester, (status, statuses) {
          return _card(status, diveStatuses: statuses, labelSize: size);
        });
        expect(heights, hasLength(1), reason: 'labelSmall $size: $heights');
      }
    });

    testWidgets('keeps its height in a row of cards that shares heights', (
      tester,
    ) async {
      // The wide dive detail page sets the Deco Status column beside Tissue
      // Loading in an IntrinsicHeight row, which asks the card's intrinsic
      // height: the reserve has to answer it.
      Future<double> rowHeight(DecoStatus status) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 260,
                          child: CompactDecoStatusCard(
                            status: status,
                            diveStatuses: [_status(_fourStops)],
                          ),
                        ),
                        const SizedBox(width: 100, height: 10),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        return tester.getSize(find.byType(IntrinsicHeight)).height;
      }

      expect(
        await rowHeight(_status(const [])),
        await rowHeight(_status(_fourStops)),
      );
    });

    testWidgets('the reserved stops are neither shown nor read out', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _card(_status(const []), diveStatuses: [_status(_fourStops)]),
      );

      expect(find.bySemanticsLabel(RegExp('12m')), findsNothing);
      expect(find.text('2 min @ 12m').hitTestable(), findsNothing);
      semantics.dispose();
    });
  });

  group('CompactDecoStatusCard units', () {
    testWidgets('shows the ceiling and stops in the diver\'s depth unit', (
      tester,
    ) async {
      await tester.pumpWidget(
        _card(
          _status(_fourStops),
          settings: const AppSettings(depthUnit: DepthUnit.feet),
        ),
      );

      expect(find.text('28.5ft'), findsOneWidget, reason: '8.7 m ceiling');
      expect(find.text('2min @ 39ft'), findsOneWidget);
      expect(find.textContaining('12m'), findsNothing);
    });
  });
}

/// A list that counts how often it is walked.
class _CountingList extends ListBase<DecoStatus> {
  _CountingList(this._inner);

  final List<DecoStatus> _inner;
  int reads = 0;

  @override
  int get length => _inner.length;

  @override
  set length(int value) => throw UnsupportedError('fixed');

  @override
  DecoStatus operator [](int index) {
    reads++;
    return _inner[index];
  }

  @override
  void operator []=(int index, DecoStatus value) =>
      throw UnsupportedError('fixed');
}
