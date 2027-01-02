import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// issue #1523 — the "Computed events" legend toggle: on a dive that carries
/// the computer's own events, the app's computed events are hidden by default
/// and can be shown/hidden independently of the plain "Events" toggle.

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<DiveProfilePoint> _profile() => List.generate(41, (i) {
  final t = i * 30;
  final double depth = t < 180
      ? 30.0 * t / 180
      : t < 900
      ? 30
      : t < 1110
      ? 30.0 * (1110 - t) / 210
      : 4;
  return DiveProfilePoint(timestamp: t, depth: depth);
});

ProfileEvent _event(int ts, ProfileEventType type, EventSource source) =>
    ProfileEvent(
      id: 'e$ts',
      diveId: 'd1',
      timestamp: ts,
      eventType: type,
      severity: EventSeverity.warning,
      source: source,
      createdAt: DateTime(2026),
    );

final _container = <ProviderContainer>[];

Widget _chart(List<ProfileEvent> events) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    child: MaterialApp(
      // A label test below asserts English strings.
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 300,
          child: Consumer(
            builder: (context, ref, _) {
              _container.add(ProviderScope.containerOf(context));
              return DiveProfileChart(profile: _profile(), events: events);
            },
          ),
        ),
      ),
    ),
  );
}

List<VerticalLine> _eventLines(WidgetTester tester) => tester
    .widget<LineChart>(find.byType(LineChart).first)
    .data
    .extraLinesData
    .verticalLines
    .where((l) => l.dashArray != null)
    .toList();

void main() {
  setUp(_container.clear);

  testWidgets(
    'computed events are hidden by default when the dive has imported events',
    (tester) async {
      await tester.pumpWidget(
        _chart([
          _event(300, ProfileEventType.ppO2High, EventSource.imported),
          _event(600, ProfileEventType.ascentRateWarning, EventSource.computed),
        ]),
      );
      await tester.pumpAndSettle();

      // Only the imported event survives the default seed.
      expect(_eventLines(tester), hasLength(1));

      final notifier = _container.first.read(profileLegendProvider.notifier);
      notifier.toggleComputedEvents(); // show computed
      await tester.pumpAndSettle();
      expect(_eventLines(tester), hasLength(2));
    },
  );

  testWidgets(
    'computed events never flash in on the first frame (issue #1523)',
    (tester) async {
      await tester.pumpWidget(
        _chart([
          _event(300, ProfileEventType.ppO2High, EventSource.imported),
          _event(600, ProfileEventType.ascentRateWarning, EventSource.computed),
        ]),
      );
      // First frame only -- before the post-frame seed callback runs.
      await tester.pump();
      expect(_eventLines(tester), hasLength(1));
    },
  );

  testWidgets('with no imported events, computed events show by default', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart([
        _event(300, ProfileEventType.ascentRateWarning, EventSource.computed),
        _event(600, ProfileEventType.safetyStopStart, EventSource.computed),
      ]),
    );
    await tester.pumpAndSettle();

    expect(_eventLines(tester), hasLength(2));
  });

  testWidgets('imported ascent warnings alone leave computed events showing', (
    tester,
  ) async {
    // Diving Log and DiveMate keep only the computer's ascent flags, not
    // its event log (#5942), so those flags do not stand in for the app's
    // safety stops, max depth and ppO2 markers.
    await tester.pumpWidget(
      _chart([
        _event(300, ProfileEventType.ascentRateWarning, EventSource.imported),
        _event(600, ProfileEventType.safetyStopStart, EventSource.computed),
      ]),
    );
    await tester.pump();
    expect(_eventLines(tester), hasLength(2));
    await tester.pumpAndSettle();
    expect(_eventLines(tester), hasLength(2));
  });

  testWidgets('a Garmin dive\'s one fast-ascent alert leaves them showing', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart([
        _event(300, ProfileEventType.ascentRateCritical, EventSource.imported),
        _event(600, ProfileEventType.safetyStopStart, EventSource.computed),
      ]),
    );
    await tester.pumpAndSettle();
    expect(_eventLines(tester), hasLength(2));
  });

  testWidgets('the computer\'s ascent flags replace computed ascent warnings', (
    tester,
  ) async {
    // The computed safety stop still shows, but a computed ascent warning
    // beside the computer's own flag would mark one fast ascent twice. Far
    // enough apart that the chart's pixel merge does not hide the second.
    await tester.pumpWidget(
      _chart([
        _event(300, ProfileEventType.ascentRateWarning, EventSource.imported),
        _event(420, ProfileEventType.ascentRateWarning, EventSource.computed),
        _event(600, ProfileEventType.safetyStopStart, EventSource.computed),
      ]),
    );
    await tester.pumpAndSettle();
    expect(_eventLines(tester), hasLength(2));
  });

  testWidgets('a critical ascent alert replaces only the flags around it', (
    tester,
  ) async {
    // A Garmin watch logs critical ascents only (#5447): the computed flags of
    // that ascent go, whichever level they have, and those elsewhere stay. All
    // far enough apart that the chart's pixel merge hides none of them.
    await tester.pumpWidget(
      _chart([
        _event(240, ProfileEventType.ascentRateWarning, EventSource.computed),
        _event(300, ProfileEventType.ascentRateCritical, EventSource.imported),
        _event(360, ProfileEventType.ascentRateCritical, EventSource.computed),
        _event(480, ProfileEventType.ascentRateCritical, EventSource.computed),
        _event(600, ProfileEventType.ascentRateWarning, EventSource.computed),
      ]),
    );
    await tester.pumpAndSettle();
    expect(_eventLines(tester).map((l) => l.x), [300, 480, 600]);
  });

  testWidgets('the plain Events toggle still hides everything', (tester) async {
    await tester.pumpWidget(
      _chart([
        _event(300, ProfileEventType.ppO2High, EventSource.imported),
        _event(600, ProfileEventType.ascentRateWarning, EventSource.computed),
      ]),
    );
    await tester.pumpAndSettle();

    final notifier = _container.first.read(profileLegendProvider.notifier);
    notifier.toggleComputedEvents(); // both visible now
    await tester.pumpAndSettle();
    expect(_eventLines(tester), hasLength(2));

    notifier.toggleEvents(); // hide all
    await tester.pumpAndSettle();
    expect(_eventLines(tester), isEmpty);
  });

  testWidgets('at one timestamp the computer\'s event outranks an equally '
      'severe computed one', (tester) async {
    // A per-source merge keeps another computer's colliding event next to
    // the computed one; the marker should carry the computer's exact label.
    await tester.pumpWidget(
      _chart([
        _event(600, ProfileEventType.ascentRateWarning, EventSource.computed),
        ProfileEvent(
          id: 'suunto',
          diveId: 'd1',
          timestamp: 600,
          eventType: ProfileEventType.ascentRateWarning,
          severity: EventSeverity.warning,
          value: ((0x18 << 8) | 5).toDouble(),
          computerId: 'c1',
          computerManufacturer: 'Suunto',
          createdAt: DateTime(2026),
        ),
        // A second kind of computer event makes this the computer's full
        // log, so its ascent alarm does not stand in for computed ascent
        // warnings and only the legend toggle decides.
        _event(1000, ProfileEventType.ppO2High, EventSource.imported),
      ]),
    );
    await tester.pumpAndSettle();
    _container.first
        .read(profileLegendProvider.notifier)
        .toggleComputedEvents();
    await tester.pumpAndSettle();

    final lines = _eventLines(tester).where((l) => l.x == 600).toList();
    expect(lines, hasLength(1));
    expect(lines.single.label.labelResolver(lines.single), 'Ascent Rate Alarm');
  });
}
