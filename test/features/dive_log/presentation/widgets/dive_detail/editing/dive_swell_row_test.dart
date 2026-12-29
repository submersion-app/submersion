import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_swell_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import '../../../../../../helpers/picker_row_tester.dart';

const _cardId = 'environment';

/// The swell input of the Environment card, bound to a sitting (issue
/// #5197). Built like the visibility row; numbers are typed a character at
/// a time, as a diver types them.
void main() {
  final l = AppLocalizationsEn();
  final bare = Dive(id: 'dive', dateTime: DateTime(2024, 6, 1, 10));
  final medium = SwellBand.medium.range;
  const imperial = AppSettings(depthUnit: DepthUnit.feet);

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final rowSession = ValueNotifier<EditSession<Dive>?>(null);
  tearDownAll(rowSession.dispose);

  Future<RecordEditController<Dive>> pumpRow(
    WidgetTester tester,
    Dive dive, {
    AppSettings settings = const AppSettings(),
    MockSettingsNotifier? notifier,
    String? rememberedMode = 'precise',
    List<Override> extra = const [],
    RecordEditController<Dive>? ownController,
  }) async {
    rowSession.value = null;
    final overrides = await getBaseOverrides(
      settingsNotifier: notifier ?? MockSettingsNotifier(settings),
    );
    // The base overrides start from empty preferences; what the device
    // remembered goes in after them.
    if (rememberedMode != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('dive_edit_swell_input_mode', rememberedMode);
    }
    // A test that ends the sitting itself passes its own controller.
    final controller =
        ownController ?? RecordEditController<Dive>(onSave: (_) async {});
    if (ownController == null) addTearDown(controller.dispose);
    controller
      ..unlock(dive)
      ..openCard(_cardId);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...overrides, ...extra],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 500,
                child: RecordEditScope<Dive>(
                  controller: controller,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        // The controller's sitting, unless a test hands
                        // the row another one.
                        ValueListenableBuilder<EditSession<Dive>?>(
                          valueListenable: rowSession,
                          builder: (context, other, _) => DiveSwellRow(
                            session: other ?? controller.session!,
                          ),
                        ),
                        const TextField(key: ValueKey('elsewhere')),
                        const SizedBox(height: 900),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  StoredSwell value(RecordEditController<Dive> controller) =>
      controller.session!.valueOf(diveSwellField);

  /// Opens the Precise row for typing.
  Future<void> focus(WidgetTester tester) async {
    await tester.tap(find.text(l.diveLog_edit_label_swellHeight));
    await tester.pump();
  }

  /// Types [text] into the open row a character at a time.
  Future<void> type(WidgetTester tester, String text) async {
    for (var end = 1; end <= text.length; end++) {
      await tester.enterText(
        find.byType(TextFormField),
        text.substring(0, end),
      );
      await tester.pump();
    }
  }

  Future<void> clear(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField), '');
    await tester.pump();
  }

  Future<void> switchTo(WidgetTester tester, String segment) async {
    await tester.tap(find.text(segment));
    await tester.pump();
  }

  final bandRow = find.byType(EnumPickerRow<SwellBand>);

  SwellBand? pickedBand(WidgetTester tester) =>
      tester.widget<EnumPickerRow<SwellBand>>(bandRow).value;

  group('precise', () {
    testWidgets('a height shows its number, and opening it is no change', (
      tester,
    ) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));

      expect(find.text('0.8 m'), findsOneWidget);
      await focus(tester);
      await tester.tap(find.byKey(const ValueKey('elsewhere')));
      await tester.pump();

      expect(controller.isDirty, isFalse);
    });

    testWidgets('a typed height names its band as shown', (tester) async {
      final controller = await pumpRow(tester, bare);
      await focus(tester);

      await type(tester, '0.8');

      expect(value(controller), const StoredSwell(meters: 0.8));
      expect(find.text('Medium'), findsOneWidget);
    });

    testWidgets('feet: 4.1 is High, as the High band reads', (tester) async {
      final controller = await pumpRow(tester, bare, settings: imperial);
      await focus(tester);

      await type(tester, '4.1');

      expect(value(controller).meters, closeTo(1.2497, 0.0001));
      expect(find.text('High'), findsOneWidget);
    });

    testWidgets('imperial: the number shown, typed back, is no change', (
      tester,
    ) async {
      final controller = await pumpRow(
        tester,
        bare.copyWith(swellHeight: 0.79),
        settings: imperial,
      );
      await focus(tester);

      await clear(tester);
      await type(tester, '2.6');

      expect(value(controller), const StoredSwell(meters: 0.79));
      expect(controller.isDirty, isFalse);
    });

    testWidgets('typing a height replaces a stored range', (tester) async {
      final controller = await pumpRow(
        tester,
        bare.copyWith(swellMinMeters: medium.minM, swellMaxMeters: medium.maxM),
      );
      await switchTo(tester, l.diveLog_edit_visibility_modePrecise);
      await focus(tester);

      await type(tester, '0.3');

      expect(value(controller), const StoredSwell(meters: 0.3));
      expect(controller.session!.working.swellRange, isNull);
    });

    testWidgets('typing and emptying over a stored range goes back to the '
        'range', (tester) async {
      final controller = await pumpRow(
        tester,
        bare.copyWith(swellMinMeters: medium.minM, swellMaxMeters: medium.maxM),
      );
      await switchTo(tester, l.diveLog_edit_visibility_modePrecise);
      await focus(tester);

      await type(tester, '0.3');
      await clear(tester);

      expect(value(controller), StoredSwell(range: medium));
      expect(controller.isDirty, isFalse);
    });

    testWidgets('emptying a height clears it', (tester) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));
      await focus(tester);

      await clear(tester);

      expect(value(controller), StoredSwell.none);
      expect(controller.isDirty, isTrue);
    });
  });

  group('range', () {
    testWidgets('a stored band range shows its band, and the sitting is '
        'clean', (tester) async {
      final controller = await pumpRow(
        tester,
        bare.copyWith(swellMinMeters: medium.minM, swellMaxMeters: medium.maxM),
      );

      expect(pickedBand(tester), SwellBand.medium);
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('0.5-1.25 m'), findsOneWidget);
      expect(controller.isDirty, isFalse);
    });

    testWidgets('a band pick saves its range; Not set clears it', (
      tester,
    ) async {
      final controller = await pumpRow(tester, bare, rememberedMode: 'range');

      await pickFromRow(tester, bandRow, 'Small');
      expect(value(controller), StoredSwell(range: SwellBand.small.range));

      await pickFromRow(tester, bandRow, l.common_placeholder_notSet);
      expect(value(controller), StoredSwell.none);
      expect(controller.isDirty, isFalse);
    });

    testWidgets('a band pick replaces a height', (tester) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));
      await switchTo(tester, l.diveLog_edit_visibility_modeRange);

      await pickFromRow(tester, bandRow, 'High');

      expect(value(controller), StoredSwell(range: SwellBand.high.range));
      expect(controller.session!.working.swellHeight, isNull);
    });

    testWidgets('an imported range crossing an edge shows itself and is '
        'kept', (tester) async {
      final controller = await pumpRow(
        tester,
        bare.copyWith(swellMinMeters: 0.3, swellMaxMeters: 0.8),
      );

      expect(pickedBand(tester), isNull);
      expect(find.text('0.3-0.8 m'), findsOneWidget);
      expect(find.text(l.common_placeholder_notSet), findsNothing);
      expect(controller.isDirty, isFalse);
    });

    testWidgets('a height the sitting holds is named in Range', (tester) async {
      await pumpRow(tester, bare.copyWith(swellHeight: 0.8));

      await switchTo(tester, l.diveLog_edit_visibility_modeRange);

      expect(pickedBand(tester), isNull);
      expect(find.text('0.8m · Medium'), findsOneWidget);
      expect(find.text(l.common_placeholder_notSet), findsNothing);
    });
  });

  group('the switch', () {
    testWidgets('a dive with a height opens in Precise', (tester) async {
      await pumpRow(tester, bare.copyWith(swellHeight: 0.8));

      expect(bandRow, findsNothing);
    });

    testWidgets('a dive with a range opens in Range', (tester) async {
      await pumpRow(
        tester,
        bare.copyWith(swellMinMeters: medium.minM, swellMaxMeters: medium.maxM),
      );

      expect(bandRow, findsOneWidget);
    });

    testWidgets('a dive with none opens in the remembered mode', (
      tester,
    ) async {
      await pumpRow(tester, bare);

      expect(bandRow, findsNothing);
    });

    testWidgets('with nothing remembered, a dive with none opens in Range', (
      tester,
    ) async {
      await pumpRow(tester, bare, rememberedMode: null);

      expect(bandRow, findsOneWidget);
    });

    testWidgets('switching alone changes nothing', (tester) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));

      await switchTo(tester, l.diveLog_edit_visibility_modeRange);
      await switchTo(tester, l.diveLog_edit_visibility_modePrecise);

      expect(controller.isDirty, isFalse);
    });
  });

  group('unreadable text', () {
    testWidgets('marks the card and leaves the sitting alone', (tester) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));
      await focus(tester);

      await type(tester, '1.2.3');

      expect(controller.invalidCardIds, {_cardId});
      // '1' and '1.2' were values on the way; what cannot be read changes
      // nothing further.
      expect(value(controller), const StoredSwell(meters: 1.2));
      expect(find.text(l.numberInput_invalidNumber('.')), findsOneWidget);
    });

    testWidgets('fixing it clears the mark', (tester) async {
      final controller = await pumpRow(tester, bare);
      await focus(tester);
      await type(tester, '1.2.3');
      expect(controller.invalidCardIds, {_cardId});

      await tester.enterText(find.byType(TextFormField), '1.5');
      await tester.pump();

      expect(controller.invalidCardIds, isEmpty);
      expect(value(controller), const StoredSwell(meters: 1.5));
    });

    testWidgets('a negative height is unreadable', (tester) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));
      await focus(tester);

      await tester.enterText(find.byType(TextFormField), '-1');
      await tester.pump();

      expect(controller.invalidCardIds, {_cardId});
      expect(value(controller), const StoredSwell(meters: 0.8));
      expect(controller.isDirty, isFalse);
    });

    testWidgets('switching to Range drops it and its mark', (tester) async {
      final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));
      await focus(tester);
      await tester.enterText(find.byType(TextFormField), '1x');
      await tester.pump();
      expect(controller.invalidCardIds, {_cardId});

      await switchTo(tester, l.diveLog_edit_visibility_modeRange);

      expect(controller.invalidCardIds, isEmpty);
      expect(value(controller), const StoredSwell(meters: 0.8));
      expect(controller.isDirty, isFalse);

      // Back in Precise the row rests on the sitting's height, not the
      // text that was dropped.
      await switchTo(tester, l.diveLog_edit_visibility_modePrecise);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('0.8 m'), findsOneWidget);
    });
  });

  testWidgets('handed another sitting, the row shows that sitting and drops '
      'its old mark', (tester) async {
    final controller = await pumpRow(tester, bare.copyWith(swellHeight: 0.8));
    await focus(tester);
    await tester.enterText(find.byType(TextFormField), 'x');
    await tester.pump();
    expect(controller.invalidCardIds, {_cardId});

    // The same row, handed a sitting on a dive stored with a band.
    final other = EditSession<Dive>(
      bare.copyWith(swellMinMeters: medium.minM, swellMaxMeters: medium.maxM),
    );
    addTearDown(other.dispose);
    rowSession.value = other;
    await tester.pump();

    expect(controller.invalidCardIds, isEmpty);
    // It opens in the input the new sitting's value was entered in.
    expect(pickedBand(tester), SwellBand.medium);
  });
}
