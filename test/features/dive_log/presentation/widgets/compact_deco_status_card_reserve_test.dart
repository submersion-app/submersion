import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_deco_status_card.dart';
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
  List<DecoStop> reserveStops = const [],
  AppSettings settings = const AppSettings(),
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier(settings)),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        // Unbounded height, as on the detail page, so the card is as tall
        // as its content.
        body: SingleChildScrollView(
          // Phone-narrow, so four stop chips wrap onto more lines.
          child: SizedBox(
            width: 260,
            child: CompactDecoStatusCard(
              status: status,
              reserveStops: reserveStops,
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

  group('mostDecoStops', () {
    test('is the stops of the moment with the most', () {
      final statuses = [
        _status(const []),
        _status(_fourStops.sublist(2)),
        _status(_fourStops),
        _status(_fourStops.sublist(3)),
      ];
      expect(mostDecoStops(statuses), _fourStops);
    });

    test('of lists with as many stops, is the one with the widest chips', () {
      const short = [
        DecoStop(depthMeters: 6, durationSeconds: 60),
        DecoStop(depthMeters: 3, durationSeconds: 60),
      ];
      const wide = [
        DecoStop(depthMeters: 21, durationSeconds: 1020),
        DecoStop(depthMeters: 18, durationSeconds: 1500),
      ];
      expect(mostDecoStops([_status(short), _status(wide)]), wide);
    });

    test('scans a dive once, however often the card rebuilds', () {
      final statuses = _CountingList([_status(const []), _status(_fourStops)]);
      expect(mostDecoStops(statuses), _fourStops);
      final scans = statuses.reads;
      expect(mostDecoStops(statuses), _fourStops);
      expect(statuses.reads, scans, reason: 'a cursor move must not rescan');
    });

    test('is empty for a dive with no stops', () {
      expect(mostDecoStops([_status(const []), _status(const [])]), isEmpty);
      expect(mostDecoStops(const []), isEmpty);
    });
  });

  group('CompactDecoStatusCard reserveStops', () {
    testWidgets('a no-deco moment is as tall as the dive\'s deco moment', (
      tester,
    ) async {
      final atDeco = await cardHeight(
        tester,
        _card(_status(_fourStops), reserveStops: _fourStops),
      );
      final beforeDeco = await cardHeight(
        tester,
        _card(_status(const []), reserveStops: _fourStops),
      );
      final unreserved = await cardHeight(tester, _card(_status(const [])));

      expect(beforeDeco, atDeco);
      expect(
        unreserved,
        lessThan(atDeco),
        reason: 'the stops must take room the reserve now holds',
      );
    });

    testWidgets('the reserved stops are neither shown nor read out', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _card(_status(const []), reserveStops: _fourStops),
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
