import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ndef_record/ndef_record.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/cylinder_passports/data/services/nfc_tag_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/emergency_tag/data/services/emergency_card_pdf_service.dart';
import 'package:submersion/features/emergency_tag/domain/entities/emergency_tag_choices.dart';
import 'package:submersion/features/emergency_tag/presentation/pages/emergency_tag_page.dart';
import 'package:submersion/features/emergency_tag/presentation/providers/emergency_tag_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../helpers/fake_nfc.dart';
import '../../../helpers/mock_providers.dart';

void main() {
  final diver = Diver(
    id: 'd1',
    name: 'Sam Diver',
    allergies: 'Penicillin',
    medicalNotes: 'Asthma as a child',
    emergencyContact: const EmergencyContact(
      name: 'Alex Diver',
      relation: 'Partner',
      phone: '+1 555 123 4567',
    ),
    insurance: const DiverInsurance(provider: 'DAN', emergencyPhone: '+1 919'),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  late List<EmergencyCardContent> printed;
  late List<EmergencyTagChoices> saved;

  /// With [diverSource], the current diver is read from it and the choices
  /// come from the real provider, so changing the source plays a save or a
  /// sync landing on the diver row.
  Future<void> pump(
    WidgetTester tester, {
    Future<Diver?> Function()? currentDiver,
    StateProvider<Diver>? diverSource,
    NfcTagService? nfc,
    EmergencyTagSave? save,
    EmergencyCardExport? export,
  }) async {
    printed = [];
    saved = [];
    await tester.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          // Without [nfc], a desktop-like device: only printing is offered.
          deviceCapabilitiesProvider.overrideWithValue(
            nfc == null
                ? DeviceCapabilities.web
                : currentDeviceCapabilities().copyWith(nfc: true),
          ),
          if (nfc != null) nfcTagServiceProvider.overrideWithValue(nfc),
          if (diverSource != null)
            currentDiverProvider.overrideWith(
              (ref) async => ref.watch(diverSource),
            )
          else ...[
            currentDiverProvider.overrideWith(
              (ref) =>
                  currentDiver == null ? Future.value(diver) : currentDiver(),
            ),
            myEmergencyTagChoicesProvider.overrideWith(
              (ref) async => EmergencyTagChoices.defaults,
            ),
          ],
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: EmergencyTagPage(
            export:
                export ??
                (content, origin, localization) async => printed.add(content),
            save:
                save ??
                (container, diverId, choices) async => saved.add(choices),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String preview(WidgetTester tester) => tester
      .widget<SelectableText>(find.byKey(const Key('emergencyTag_previewText')))
      .data!;

  testWidgets('previews the chosen details, most urgent first', (tester) async {
    await pump(tester);
    final text = preview(tester);
    expect(text, startsWith('EMERGENCY INFO\nName: Sam Diver\n'));
    expect(text, contains('Allergies: Penicillin'));
    expect(text, contains('Emergency contact: Alex Diver (Partner)'));
    expect(text, isNot(contains('Asthma')));
    expect(find.textContaining('bytes on the tag'), findsOneWidget);
  });

  testWidgets('a field with nothing recorded cannot be switched on', (
    tester,
  ) async {
    await pump(tester);
    final tile = tester.widget<SwitchListTile>(
      find.byKey(const Key('emergencyTag_field_bloodType')),
    );
    expect(tile.onChanged, isNull);
    expect(tile.value, isFalse);
  });

  testWidgets('switching a field on adds it to the preview', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('emergencyTag_field_medicalNotes')));
    await tester.pumpAndSettle();
    expect(preview(tester), contains('Medical notes: Asthma as a child'));
    expect(
      saved.single.fields.contains(EmergencyTagField.medicalNotes),
      isTrue,
    );
  });

  testWidgets('quick changes save one at a time, ending on the newest', (
    tester,
  ) async {
    final inFlight = <Completer<void>>[];
    await pump(
      tester,
      save: (container, diverId, choices) {
        saved.add(choices);
        return (inFlight..add(Completer<void>())).last.future;
      },
    );
    await tester.tap(find.byKey(const Key('emergencyTag_field_medicalNotes')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('emergencyTag_includeText')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('emergencyTag_includeText')));
    await tester.pump();
    // The first save is still running, so nothing else has started.
    expect(saved, hasLength(1));
    inFlight.last.complete();
    await tester.pump();
    // The two later changes collapse into one save of the newest choices.
    expect(saved, hasLength(2));
    expect(saved.last.includeText, isTrue);
    expect(saved.last.fields, contains(EmergencyTagField.medicalNotes));
    inFlight.last.complete();
    await tester.pumpAndSettle();
    expect(saved, hasLength(2));
  });

  testWidgets('a save that fails says so', (tester) async {
    await pump(
      tester,
      save: (container, diverId, choices) async =>
          throw StateError('disk full'),
    );
    await tester.tap(find.byKey(const Key('emergencyTag_field_medicalNotes')));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't save your emergency tag choices. Please try again."),
      findsOneWidget,
    );
    // The switch keeps the diver's choice while they try again.
    expect(preview(tester), contains('Medical notes: Asthma as a child'));
  });

  testWidgets('no NFC: no write button, and the card still prints', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const Key('emergencyTag_write')), findsNothing);
    await tester.tap(find.byKey(const Key('emergencyTag_print')));
    await tester.pumpAndSettle();
    expect(printed, hasLength(1));
    expect(printed.single.lines.first, 'EMERGENCY INFO');
    expect(printed.single.qrData, startsWith('https://submersion.app/e#'));
  });

  testWidgets('a link tag can leave the text off; a call tag cannot', (
    tester,
  ) async {
    await pump(tester);
    final withText = find.textContaining('bytes on the tag');
    final before = tester.widget<Text>(withText).data!;
    await tester.tap(find.byKey(const Key('emergencyTag_includeText')));
    await tester.pumpAndSettle();
    expect(saved.last.includeText, isFalse);
    expect(tester.widget<Text>(withText).data, isNot(before));
    await tester.tap(find.byKey(const Key('emergencyTag_tapCall')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('emergencyTag_includeText')), findsNothing);
  });

  testWidgets('a call tag prints the number it dials', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('emergencyTag_tapCall')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('emergencyTag_callTarget')), findsOneWidget);
    await tester.tap(find.byKey(const Key('emergencyTag_print')));
    await tester.pumpAndSettle();
    expect(printed.single.qrData, 'tel:+15551234567');
  });

  testWidgets('a call tag can dial the insurer instead', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('emergencyTag_tapCall')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('emergencyTag_callTarget')));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Insurer's 24-hour line").last);
    await tester.pumpAndSettle();
    expect(saved.last.callTarget, EmergencyCallTarget.insurer);
    await tester.tap(find.byKey(const Key('emergencyTag_print')));
    await tester.pumpAndSettle();
    expect(printed.single.qrData, 'tel:+1919');
    expect(printed.single.qrCaption, 'Scan to call.');
  });

  testWidgets('with no diver profile it says what to add', (tester) async {
    await pump(tester, currentDiver: () async => null);
    expect(find.textContaining('No diver profile data'), findsOneWidget);
    expect(find.byKey(const Key('emergencyTag_print')), findsNothing);
  });

  testWidgets('a diver that fails to load shows an error', (tester) async {
    await pump(tester, currentDiver: () => Future.error(StateError('boom')));
    expect(find.byKey(const Key('emergencyTag_print')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  group('on a phone with NFC', () {
    Future<void> onAndroid(Future<void> Function() body) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets('Write NFC tag writes the link and the text', (tester) async {
      await onAndroid(() async {
        final tag = FakeTagHandle();
        await pump(tester, nfc: FakeNfcTagService(tag: tag));
        final write = find.byKey(const Key('emergencyTag_write'));
        expect(tester.widget<FilledButton>(write).onPressed, isNotNull);
        await tester.tap(write);
        await tester.pumpAndSettle();
        final records = tag.stored!.records;
        expect(records, hasLength(2));
        expect(records.first.typeNameFormat, TypeNameFormat.wellKnown);
        expect(records.last.type, [0x54]);
      });
    });

    testWidgets('NFC turned off disables writing and says why', (tester) async {
      await onAndroid(() async {
        await pump(
          tester,
          nfc: FakeNfcTagService(supportValue: NfcSupport.disabled),
        );
        final write = find.byKey(const Key('emergencyTag_write'));
        expect(tester.widget<FilledButton>(write).onPressed, isNull);
        expect(find.textContaining('NFC'), findsWidgets);
      });
    });
  });

  testWidgets('with no numbers recorded, calling is off and says why', (
    tester,
  ) async {
    final noNumbers = Diver(
      id: 'd2',
      name: 'Sam Diver',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await pump(tester, currentDiver: () async => noNumbers);
    expect(
      find.textContaining('Add a phone number to an emergency contact'),
      findsOneWidget,
    );
  });

  testWidgets('details too big for common tags are flagged', (tester) async {
    final wordy = diver.copyWith(medicalNotes: 'Asthma. ' * 150);
    await pump(tester, currentDiver: () async => wordy);
    await tester.tap(find.byKey(const Key('emergencyTag_field_medicalNotes')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Too big for common tags'), findsOneWidget);
    // Not by colour alone: the line carries an icon too.
    expect(
      find.descendant(
        of: find.byKey(const Key('emergencyTag_sizeTooBig')),
        matching: find.byType(Icon),
      ),
      findsOneWidget,
    );
  });

  group('when the diver row changes under the page', () {
    late StateProvider<Diver> source;
    setUp(() => source = StateProvider<Diver>((ref) => diver));

    testWidgets('a save landing keeps the page, never a spinner', (
      tester,
    ) async {
      await pump(tester, diverSource: source);
      final before = tester.element(
        find.byKey(const Key('emergencyTag_previewText')),
      );
      final container = ProviderScope.containerOf(before);
      final next = EmergencyTagChoices.defaults.copyWith(includeText: false);
      container.read(source.notifier).state = diver.copyWith(
        emergencyTagShare: next.toJson(),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
      final after = tester.element(
        find.byKey(const Key('emergencyTag_previewText')),
      );
      expect(identical(before, after), isTrue);
    });

    testWidgets('a profile switch mid-save keeps queued changes on their '
        'own diver, and shows the new diver\'s choices', (tester) async {
      final inFlight = <Completer<void>>[];
      final savedFor = <String>[];
      await pump(
        tester,
        diverSource: source,
        save: (container, diverId, choices) {
          savedFor.add(diverId);
          return (inFlight..add(Completer<void>())).last.future;
        },
      );
      await tester.tap(
        find.byKey(const Key('emergencyTag_field_medicalNotes')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('emergencyTag_includeText')));
      await tester.pump();
      expect(savedFor, ['d1']);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(EmergencyTagPage)),
      );
      container.read(source.notifier).state = diver.copyWith(
        id: 'd2',
        name: 'Kim Diver',
      );
      await tester.pump();
      inFlight.last.complete();
      await tester.pump();
      // The queued change was made on Sam's page, so it is Sam's.
      expect(savedFor, ['d1', 'd1']);
      inFlight.last.complete();
      await tester.pumpAndSettle();
      // Kim's page shows Kim's stored choices, not Sam's toggles.
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const Key('emergencyTag_includeText')),
            )
            .value,
        isTrue,
      );
      expect(preview(tester), isNot(contains('Medical notes')));
    });

    testWidgets('a change on the next profile never drops the last '
        "profile's pending change", (tester) async {
      final inFlight = <Completer<void>>[];
      final savedFor = <(String, EmergencyTagChoices)>[];
      await pump(
        tester,
        diverSource: source,
        save: (container, diverId, choices) {
          savedFor.add((diverId, choices));
          return (inFlight..add(Completer<void>())).last.future;
        },
      );
      // Sam: one save running, the latest change waiting behind it.
      await tester.tap(
        find.byKey(const Key('emergencyTag_field_medicalNotes')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('emergencyTag_includeText')));
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(EmergencyTagPage)),
      );
      container.read(source.notifier).state = diver.copyWith(
        id: 'd2',
        name: 'Kim Diver',
      );
      await tester.pumpAndSettle();
      expect(preview(tester), contains('Name: Kim Diver'));
      expect(savedFor, hasLength(1));
      // Kim changes something before Sam's first save finishes.
      await tester.tap(find.byKey(const Key('emergencyTag_field_allergies')));
      await tester.pump();

      expect(savedFor, hasLength(1));
      inFlight[0].complete();
      await tester.pumpAndSettle();
      expect(savedFor, hasLength(2));
      inFlight[1].complete();
      await tester.pumpAndSettle();
      expect(savedFor, hasLength(3));
      inFlight[2].complete();
      await tester.pumpAndSettle();

      expect([for (final (id, _) in savedFor) id], ['d1', 'd1', 'd2']);
      // Sam's latest change reached Sam's row.
      expect(savedFor[1].$2.includeText, isFalse);
      expect(savedFor[1].$2.fields, contains(EmergencyTagField.medicalNotes));
      // Kim's change is Kim's own, with none of Sam's toggles.
      expect(savedFor[2].$2.includeText, isTrue);
      expect(
        savedFor[2].$2.fields,
        isNot(contains(EmergencyTagField.allergies)),
      );
    });

    testWidgets('choices synced from elsewhere are shown', (tester) async {
      await pump(tester, diverSource: source);
      bool includeText() => tester
          .widget<SwitchListTile>(
            find.byKey(const Key('emergencyTag_includeText')),
          )
          .value;
      expect(includeText(), isTrue);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EmergencyTagPage)),
      );
      container.read(source.notifier).state = diver.copyWith(
        emergencyTagShare: EmergencyTagChoices.defaults
            .copyWith(includeText: false)
            .toJson(),
      );
      await tester.pumpAndSettle();
      expect(includeText(), isFalse);
    });
  });

  testWidgets('a card that cannot be made says so', (tester) async {
    var calls = 0;
    await pump(
      tester,
      export: (content, origin, localization) async {
        calls++;
        throw StateError('no share sheet');
      },
    );
    await tester.tap(find.byKey(const Key('emergencyTag_print')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(
      find.text('The card could not be made. Please try again.'),
      findsOne,
    );
  });

  testWidgets('a second tap while the card is being made is ignored', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await pump(
      tester,
      export: (content, origin, localization) {
        calls++;
        return pending.future;
      },
    );
    await tester.tap(find.byKey(const Key('emergencyTag_print')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('emergencyTag_print')));
    await tester.pump();
    expect(calls, 1);
    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a link tag without the text says the tag holds only the link', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const Key('emergencyTag_previewLinkOnly')), findsNothing);
    await tester.tap(find.byKey(const Key('emergencyTag_includeText')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('emergencyTag_previewLinkOnly')),
      findsOneWidget,
    );
  });

  testWidgets('a tag too small for even the name says so in its own words', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await pump(
        tester,
        nfc: FakeNfcTagService(tag: FakeTagHandle(maxMessageBytes: 20)),
      );
      await tester.tap(find.byKey(const Key('emergencyTag_write')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This tag is too small (20 bytes) to hold even your name and the '
          'link or number.',
        ),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
