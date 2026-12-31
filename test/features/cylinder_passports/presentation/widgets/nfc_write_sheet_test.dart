import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/tag_fill.dart';
import 'package:submersion/features/cylinder_passports/data/services/nfc_tag_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/recent_passport_tags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_passport_payload.dart';
import 'package:submersion/features/cylinder_passports/domain/services/ndef_fit.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_ndef.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_payload_codec.dart';
import 'package:submersion/features/cylinder_passports/presentation/widgets/nfc_write_sheet.dart';
import 'package:submersion/features/gear_passports/domain/entities/gear_tag_payload.dart';
import 'package:submersion/features/gear_passports/domain/services/gear_tag_ndef.dart';
import 'package:submersion/features/gear_passports/presentation/utils/gear_tag_write.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_nfc.dart';
import '../../../../helpers/folded_duo_window.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  const id = '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab';
  final payload = CylinderPassportPayload(
    passportId: id,
    writtenOn: DateTime(2026, 9, 25),
    name: 'Club 10',
    serial: 'AB12345',
    volumeL: 10,
    workingPressureBar: 300,
    material: TankMaterial.steel,
  );

  /// Opens the sheet from a button; returns the strings.
  Future<AppLocalizations> open(
    WidgetTester tester,
    FakeNfcTagService nfc, {
    void Function(ProviderContainer container)? beforeTap,
    CylinderPassportPayload? writing,
  }) async {
    final overrides = await getBaseOverrides(nfcTagService: nfc);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showNfcWriteSheet(context, payload: writing ?? payload),
            child: const Text('open'),
          ),
        ),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.text('open')));
    beforeTap?.call(
      ProviderScope.containerOf(tester.element(find.text('open'))),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return l10n;
  }

  testWidgets('a written tag reports its type, capacity and what fit', (
    tester,
  ) async {
    final tag = FakeTagHandle();
    final l10n = await open(tester, FakeNfcTagService(tag: tag));
    expect(find.text(l10n.passport_nfc_written), findsOneWidget);
    expect(
      find.text(l10n.passport_nfc_tagInfo('NFC Forum Type 2', 496)),
      findsOneWidget,
    );
    expect(find.text(l10n.passport_nfc_allFields), findsOneWidget);
    expect(
      firstPassportUri(tag.stored!),
      PassportPayloadCodec.httpsUrl(payload),
    );
  });

  testWidgets('a small tag names what was left off', (tester) async {
    final tag = FakeTagHandle(maxMessageBytes: 100, typeLabel: null);
    final l10n = await open(tester, FakeNfcTagService(tag: tag));
    final plan = planPassportMessage(payload, maxMessageBytes: 100)!;
    final names = plan.droppedKeys
        .map((k) => tagFieldLabel(l10n, k))
        .join(', ');
    expect(find.text(l10n.passport_nfc_fieldsDropped(names)), findsOneWidget);
    expect(find.text(l10n.passport_nfc_capacity(100)), findsOneWidget);
  });

  testWidgets('a locked tag says so', (tester) async {
    final l10n = await open(
      tester,
      FakeNfcTagService(tag: FakeTagHandle(isWritable: false)),
    );
    expect(find.text(l10n.passport_nfc_readOnly), findsOneWidget);
    expect(find.text(l10n.passport_nfc_retry), findsOneWidget);
  });

  testWidgets('a tag that cannot hold a link says so', (tester) async {
    final l10n = await open(tester, FakeNfcTagService());
    expect(find.text(l10n.passport_nfc_notNdef), findsOneWidget);
  });

  testWidgets('a tag too small for the identity says so', (tester) async {
    final l10n = await open(
      tester,
      FakeNfcTagService(tag: FakeTagHandle(maxMessageBytes: 40)),
    );
    expect(find.text(l10n.passport_nfc_tooSmall(40)), findsOneWidget);
  });

  testWidgets('a failed write retries from the start', (tester) async {
    final tag = FakeTagHandle(writeError: PlatformException(code: 'io'));
    final nfc = FakeNfcTagService(tag: tag);
    final l10n = await open(tester, nfc);
    expect(find.text(l10n.passport_nfc_writeFailed), findsOneWidget);
    tag.writeError = null;
    await tester.tap(find.text(l10n.passport_nfc_retry));
    await tester.pumpAndSettle();
    expect(find.text(l10n.passport_nfc_written), findsOneWidget);
    expect(nfc.sessions, 2);
    expect(tag.writes, 2);
  });

  testWidgets('closing the system sheet closes quietly', (tester) async {
    await open(tester, FakeNfcTagService(cancelled: true));
    expect(find.byType(NfcWriteSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the iOS sheet closes as the write ended', (tester) async {
    final locked = FakeNfcTagService(tag: FakeTagHandle(isWritable: false));
    final l10n = await open(tester, locked);
    expect(locked.lastIosEnd?.error, l10n.passport_nfc_readOnly);
    await tester.tap(find.text(l10n.common_action_close));
    await tester.pumpAndSettle();

    final good = FakeNfcTagService(tag: FakeTagHandle());
    await open(tester, good);
    expect(good.lastIosEnd?.alert, l10n.passport_nfc_written);
    expect(good.lastIosEnd?.error, isNull);
  });

  testWidgets('Cancel closes only the sheet', (tester) async {
    final nfc = FakeNfcTagService(tag: FakeTagHandle(), waitForCancel: true);
    final overrides = await getBaseOverrides(nfcTagService: nfc);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: Builder(
                    builder: (pageContext) => TextButton(
                      onPressed: () =>
                          showNfcWriteSheet(pageContext, payload: payload),
                      child: const Text('write'),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('passport'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('passport'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('write'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.text('write')));
    await tester.tap(find.text(l10n.common_action_cancel));
    await tester.pumpAndSettle();
    expect(find.byType(NfcWriteSheet), findsNothing);
    // The page under the sheet is still there.
    expect(find.text('write'), findsOneWidget);
    expect(nfc.cancels, 1);
  });

  testWidgets(
    'a tag written here is remembered before the session ends, so its '
    're-dispatch is dropped',
    (tester) async {
      final nfc = FakeNfcTagService(tag: FakeTagHandle());
      bool? notedBeforeEnd;
      await open(
        tester,
        nfc,
        beforeTap: (container) => nfc.beforeEnd = () =>
            notedBeforeEnd = container
                .read(recentPassportTagsProvider)
                .wasJustHandled(PassportPayloadCodec.httpsUrl(payload)),
      );
      expect(notedBeforeEnd, isTrue);
    },
  );

  testWidgets(
    'a locked tag holding a passport is remembered, so its re-dispatch is '
    'dropped',
    (tester) async {
      const held =
          'https://submersion.app/c#f=1&p=11111111-2222-4333-8444-555555555555';
      final nfc = FakeNfcTagService(
        tag: FakeTagHandle(
          isWritable: false,
          stored: NdefMessage(records: [uriRecord(held)]),
        ),
      );
      await open(tester, nfc);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NfcWriteSheet)),
      );
      expect(
        container.read(recentPassportTagsProvider).wasJustHandled(held),
        isTrue,
      );
    },
  );

  testWidgets('a session that fails outright says the write failed', (
    tester,
  ) async {
    final nfc = FakeNfcTagService(
      tag: FakeTagHandle(),
      sessionError: PlatformException(code: 'session_already_exists'),
    );
    final l10n = await open(tester, nfc);
    expect(find.text(l10n.passport_nfc_writeFailed), findsOneWidget);
    expect(find.text(l10n.passport_nfc_retry), findsOneWidget);
  });

  testWidgets('Done closes the sheet after a write', (tester) async {
    final l10n = await open(tester, FakeNfcTagService(tag: FakeTagHandle()));
    await tester.tap(find.text(l10n.common_action_done));
    await tester.pumpAndSettle();
    expect(find.byType(NfcWriteSheet), findsNothing);
  });

  test('every key a small tag can drop has a readable name', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    for (final key in NdefFit.dropOrder) {
      final label = tagFieldLabel(l10n, key);
      expect(label, isNot(key), reason: key);
      expect(label, isNotEmpty, reason: key);
    }
  });

  testWidgets(
    'a session the system ended says the write failed, logged as no error',
    (tester) async {
      // An iOS timeout is the diver not presenting a tag: expected, so it
      // is not reported as an error.
      final levels = <LogLevel>[];
      final sub = LoggerService.logStream.listen((e) => levels.add(e.level));
      addTearDown(sub.cancel);
      final l10n = await open(
        tester,
        FakeNfcTagService(sessionError: const NfcSessionFailed('timeout')),
      );
      expect(find.text(l10n.passport_nfc_writeFailed), findsOneWidget);
      expect(levels, isNot(contains(LogLevel.error)));
    },
  );

  testWidgets('a written fill is named on the result', (tester) async {
    final fill = TagFill(
      id: '3f0c2b8e-6a1d-4c47-9e2a-5b7d8c9e0f11',
      filledAt: DateTime.utc(2026, 9, 28, 9, 30),
      o2Percent: 32,
    );
    final l10n = await open(
      tester,
      FakeNfcTagService(tag: FakeTagHandle()),
      writing: payload.copyWith(fill: fill),
    );
    expect(find.text(l10n.passport_nfc_fillIncluded), findsOneWidget);
  });

  testWidgets('a write without a fill says nothing about one', (tester) async {
    final l10n = await open(tester, FakeNfcTagService(tag: FakeTagHandle()));
    expect(find.text(l10n.passport_nfc_fillIncluded), findsNothing);
  });

  testWidgets('a gear tag is written and names its own dropped fields', (
    tester,
  ) async {
    final gear = GearTagPayload(
      passportId: id,
      typeCode: 'firstStage',
      writtenOn: DateTime(2026, 10, 10),
      name: 'Apeks XTX50 primary',
      brand: 'Apeks',
      model: 'XTX50',
      serial: 'AB12345',
      lastService: DateTime(2026, 3, 2),
    );
    final tag = FakeTagHandle(maxMessageBytes: 137, typeLabel: null);
    final overrides = await getBaseOverrides(
      nfcTagService: FakeNfcTagService(tag: tag),
    );
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showTagWriteSheet(context, request: gearTagWriteRequest(gear)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.text('open')));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final plan = planGearMessage(gear, maxMessageBytes: 137)!;
    expect(plan.droppedKeys.first, 'ls');
    expect(find.text(l10n.passport_nfc_written), findsOneWidget);
    final names = plan.droppedKeys
        .map((k) => gearTagFieldLabel(l10n, k))
        .join(', ');
    expect(find.text(l10n.passport_nfc_fieldsDropped(names)), findsOneWidget);
    expect(names, contains(l10n.gearPassport_field_lastService));
    expect(firstPassportUri(tag.stored!), plan.url);
    expect(plan.url, startsWith('https://submersion.app/g#'));
  });

  testWidgets('Done stays in reach in a short window', (tester) async {
    useFoldedDuoLandscape(tester);
    final l10n = await open(tester, FakeNfcTagService(tag: FakeTagHandle()));
    await expectCanReach(tester, find.text(l10n.common_action_done));
  });
}
