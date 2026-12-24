import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'transmitter_edit_page_harness.dart';

/// A transmitter on a configuration's cylinder: its setup is not used.
class _OnConfiguration extends TransmitterRepository {
  @override
  Future<bool> isOnConfiguration(
    String equipmentId, {
    required String? diverId,
  }) async => true;
}

/// The rental cylinders switch in a transmitter's setup (issue #5838).
void main() {
  late MockCurrentDiverIdNotifier diverIdNotifier;
  late SharedPreferences prefs;

  final rentalSwitch = find.byKey(const Key('transmitter_rental'));
  final gearTile = find.byKey(const Key('transmitter_gear'));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await setUpTestDatabase();
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver-1', 'A', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO equipment (id, diver_id, name, type, created_at, "
      "updated_at) VALUES ('tx-gear', 'diver-1', 'Back gas tx', "
      "'transmitter', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO equipment (id, diver_id, name, type, created_at, "
      "updated_at) VALUES ('cyl', 'diver-1', 'Blue AL80', 'tank', 1, 1)",
    );
    diverIdNotifier = MockCurrentDiverIdNotifier();
    await diverIdNotifier.setCurrentDiver('diver-1');
  });
  tearDown(tearDownTestDatabase);

  Future<Transmitter> storedKey() async =>
      (await TransmitterRepository().getForDiver('diver-1')).single;

  Future<void> save(WidgetTester tester) async {
    // Save enables on the next frame.
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('the switch is off and the cylinder row shows', (tester) async {
    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(diverIdNotifier, prefs),
    );

    expect(tester.widget<SwitchListTile>(rentalSwitch).value, isFalse);
    expect(find.text('Used on rental cylinders'), findsOneWidget);
    expect(
      find.text(
        'For a transmitter you move between rented cylinders. It counts as '
        'set up.',
      ),
      findsOneWidget,
    );
    expect(gearTile, findsOneWidget);
  });

  testWidgets('turned on, the cylinder row goes and a save with no size is '
      'set up', (tester) async {
    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(diverIdNotifier, prefs),
    );
    await tester.enterText(find.byKey(const Key('transmitter_serial')), '777');
    await tester.tap(rentalSwitch);
    await tester.pumpAndSettle();

    expect(gearTile, findsNothing);
    expect(
      find.text('The cylinder this transmitter reports pressure for'),
      findsNothing,
    );

    await save(tester);

    final key = await storedKey();
    expect(key.onRentalCylinders, isTrue);
    expect(key.equipmentId, isNull);
    expect(key.isSetUp, isTrue);
  });

  testWidgets('turning it on drops a cylinder the key was linked to, and '
      'turning it off shows an empty row', (tester) async {
    await TransmitterRepository().create(
      Transmitter(
        id: 'k1',
        diverId: 'diver-1',
        transmitterSerial: '555',
        label: 'Back gas tx',
        equipmentId: 'cyl',
        transmitterEquipmentId: 'tx-gear',
        createdAt: DateTime.utc(2026, 9, 1),
        updatedAt: DateTime.utc(2026, 9, 1),
      ),
    );
    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(diverIdNotifier, prefs, transmitterId: 'k1'),
    );
    expect(find.text('Blue AL80'), findsOneWidget);

    await tester.tap(rentalSwitch);
    await tester.pumpAndSettle();
    expect(find.text('Blue AL80'), findsNothing);
    await save(tester);

    final key = await storedKey();
    expect(key.onRentalCylinders, isTrue);
    expect(key.equipmentId, isNull);

    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(diverIdNotifier, prefs, transmitterId: 'k1'),
    );
    expect(tester.widget<SwitchListTile>(rentalSwitch).value, isTrue);
    await tester.tap(rentalSwitch);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: gearTile, matching: find.text('None')),
      findsOneWidget,
    );
  });

  testWidgets('the clear button drops the linked cylinder', (tester) async {
    await TransmitterRepository().create(
      Transmitter(
        id: 'k1',
        diverId: 'diver-1',
        transmitterSerial: '555',
        label: 'Back gas tx',
        equipmentId: 'cyl',
        transmitterEquipmentId: 'tx-gear',
        createdAt: DateTime.utc(2026, 9, 1),
        updatedAt: DateTime.utc(2026, 9, 1),
      ),
    );
    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(diverIdNotifier, prefs, transmitterId: 'k1'),
    );
    expect(find.text('Blue AL80'), findsOneWidget);

    await tester.tap(
      find.descendant(of: gearTile, matching: find.byIcon(Icons.clear)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Blue AL80'), findsNothing);
    expect(
      find.descendant(of: gearTile, matching: find.text('None')),
      findsOneWidget,
    );
    await save(tester);
    final key = await storedKey();
    expect(key.equipmentId, isNull);
    expect(key.onRentalCylinders, isFalse);
  });

  testWidgets('a transmitter on a configuration is offered no switch', (
    tester,
  ) async {
    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(
        diverIdNotifier,
        prefs,
        repository: _OnConfiguration(),
      ),
    );

    expect(rentalSwitch, findsNothing);
    expect(gearTile, findsOneWidget);
  });

  testWidgets('on a configuration, a key stored with the switch on still '
      'shows the cylinder row', (tester) async {
    await TransmitterRepository().create(
      Transmitter(
        id: 'k1',
        diverId: 'diver-1',
        transmitterSerial: '555',
        label: 'Back gas tx',
        transmitterEquipmentId: 'tx-gear',
        onRentalCylinders: true,
        createdAt: DateTime.utc(2026, 9, 1),
        updatedAt: DateTime.utc(2026, 9, 1),
      ),
    );
    await pumpTransmitterPage(
      tester,
      buildTransmitterPage(
        diverIdNotifier,
        prefs,
        transmitterId: 'k1',
        repository: _OnConfiguration(),
      ),
    );

    expect(rentalSwitch, findsNothing);
    expect(gearTile, findsOneWidget);
  });

  testWidgets('the switch row fits a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildTransmitterPage(diverIdNotifier, prefs));
    await tester.pumpAndSettle();

    expect(rentalSwitch, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
