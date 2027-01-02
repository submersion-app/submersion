import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Holds a fixed card config without touching a repository.
class _FixedCardConfigNotifier extends CardViewConfigNotifier {
  _FixedCardConfigNotifier(CardViewConfig config)
    : super.withMode(config.mode) {
    state = config;
  }
}

/// A dive card's Surface Interval slot shows the gap the dive page shows,
/// not only an interval the computer or diver stored (issue #5999 follow-up).
void main() {
  const computed = Duration(days: 90, hours: 21);

  Future<void> pumpCard(
    WidgetTester tester, {
    required CardViewConfig config,
    Duration? stored,
    VoidCallback? onIntervalsRead,
  }) async {
    final date = DateTime(2023, 1, 21, 10, 27);
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          if (config.mode == ListViewMode.compact)
            compactCardConfigProvider.overrideWith(
              (ref) => _FixedCardConfigNotifier(config),
            )
          else
            detailedCardConfigProvider.overrideWith(
              (ref) => _FixedCardConfigNotifier(config),
            ),
          diveSurfaceIntervalsProvider.overrideWith((ref) async {
            onIntervalsRead?.call();
            return {'dive-1': stored ?? computed};
          }),
        ],
        child: DiveListItem(
          summary: DiveSummary(
            id: 'dive-1',
            dateTime: date,
            runtime: const Duration(minutes: 22),
            sortTimestamp: 0,
          ),
          fullDive: Dive(id: 'dive-1', dateTime: date, surfaceInterval: stored),
          diveNumber: 1454,
          viewMode: config.mode,
          diveTypeLabelResolver: (id) => id,
          diveTypeShortLabelResolver: (id) => id,
          diveTypeListVisibilityPredicate: (_) => true,
          diveTypeIdOrder: (ids) => ids.toList(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a compact stat slot shows the computed interval', (
    tester,
  ) async {
    await pumpCard(
      tester,
      config: const CardViewConfig(
        mode: ListViewMode.compact,
        slots: [
          CardSlotConfig(slotId: 'title', field: DiveField.siteName),
          CardSlotConfig(slotId: 'date', field: DiveField.dateTime),
          CardSlotConfig(slotId: 'stat1', field: DiveField.maxDepth),
          CardSlotConfig(slotId: 'stat2', field: DiveField.surfaceInterval),
        ],
      ),
    );

    expect(find.textContaining('90d 21h'), findsOneWidget);
  });

  testWidgets('a detailed extra field shows the computed interval', (
    tester,
  ) async {
    await pumpCard(
      tester,
      config: const CardViewConfig(
        mode: ListViewMode.detailed,
        slots: [],
        extraFields: [DiveField.surfaceInterval],
      ),
    );

    expect(find.textContaining('90d 21h'), findsOneWidget);
  });

  testWidgets('a stored interval is shown as stored', (tester) async {
    await pumpCard(
      tester,
      stored: const Duration(hours: 1, minutes: 5),
      config: const CardViewConfig(
        mode: ListViewMode.detailed,
        slots: [],
        extraFields: [DiveField.surfaceInterval],
      ),
    );

    expect(find.textContaining('1h 5m'), findsOneWidget);
    expect(find.textContaining('90d'), findsNothing);
  });

  // The intervals come from a query over the whole log, so an optional stat
  // only asks for them where the row has room to show it (issue #6240).
  testWidgets('an optional stat reads the intervals only where it shows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    var reads = 0;
    final compact = CardViewConfig.defaultCompact();
    await pumpCard(
      tester,
      onIntervalsRead: () => reads++,
      config: compact.copyWith(
        slots: [
          ...compact.slots,
          const CardSlotConfig(
            slotId: CardViewConfig.stat3SlotId,
            field: DiveField.surfaceInterval,
          ),
        ],
      ),
    );
    expect(reads, 0);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.textContaining('90d 21h'), findsOneWidget);

    // Narrow again, the row lets go of them.
    tester.view.physicalSize = const Size(320, 800);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DiveListItem)),
    );
    expect(container.exists(diveSurfaceIntervalsProvider), isFalse);
  });
}
