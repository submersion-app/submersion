import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_location_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_location_filter_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _allKey = ValueKey('equipment_filter_location_all');

EquipmentLocation _place(String name) => EquipmentLocation(
  id: name,
  name: name,
  kind: EquipmentLocationKind.storage,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Future<List<(Set<String>, bool)>> _pump(
  WidgetTester tester, {
  required List<EquipmentLocation> places,
  Set<String> locationNames = const {},
  bool noLocation = false,
}) async {
  final calls = <(Set<String>, bool)>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        equipmentLocationsProvider.overrideWith((ref) async => places),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: EquipmentLocationFilterSection(
            locationNames: locationNames,
            noLocation: noLocation,
            onChanged: (names, none) => calls.add((names, none)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return calls;
}

bool _allSelected(WidgetTester tester) => tester
    .widget<FilterChip>(
      find.descendant(
        of: find.byKey(_allKey),
        matching: find.byType(FilterChip),
      ),
    )
    .selected;

void main() {
  group('location All chip (issue #2028)', () {
    testWidgets('is ticked with no place chosen', (tester) async {
      await _pump(tester, places: [_place('Garage')]);
      expect(_allSelected(tester), isTrue);
    });

    testWidgets('No location alone unticks it', (tester) async {
      await _pump(tester, places: [_place('Garage')], noLocation: true);
      expect(_allSelected(tester), isFalse);
    });

    testWidgets('clears places and No location in one tap', (tester) async {
      final calls = await _pump(
        tester,
        places: [_place('Garage')],
        locationNames: {'Garage'},
        noLocation: true,
      );
      expect(_allSelected(tester), isFalse);
      await tester.tap(find.byKey(_allKey));
      await tester.pump();
      expect(calls, hasLength(1));
      expect(calls.single.$1, isEmpty);
      expect(calls.single.$2, isFalse);
    });

    testWidgets('a held place with none left keeps the row', (tester) async {
      final calls = await _pump(
        tester,
        places: const [],
        locationNames: {'Gone'},
      );
      expect(_allSelected(tester), isFalse);
      await tester.tap(find.byKey(_allKey));
      await tester.pump();
      expect(calls.single.$1, isEmpty);
      expect(calls.single.$2, isFalse);
    });

    testWidgets('the section and its chip stay hidden with no places', (
      tester,
    ) async {
      await _pump(tester, places: const []);
      expect(find.byKey(_allKey), findsNothing);
    });
  });
}
