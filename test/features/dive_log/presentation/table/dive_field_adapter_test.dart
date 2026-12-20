import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/table/dive_field_adapter.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';

void main() {
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 4, 1),
    maxDepth: 23.4,
  );

  test('surface interval reads the computed map', () {
    final adapter = DiveFieldAdapter(
      surfaceIntervals: const {'d1': Duration(minutes: 75)},
    );
    expect(
      adapter.extractValue(DiveField.surfaceInterval, dive),
      const Duration(minutes: 75),
    );
  });

  test('names a gas column in the language it is given (issue #5744)', () {
    final air = dive.copyWith(tanks: const [DiveTank(id: 'tank-air')]);
    expect(
      DiveFieldAdapter(
        l10n: AppLocalizationsDe(),
      ).extractValue(DiveField.primaryGas, air),
      'Luft',
    );
    expect(DiveFieldAdapter().extractValue(DiveField.primaryGas, air), 'Air');
  });

  test('a dive missing from the map shows its stored interval', () {
    final stored = dive.copyWith(surfaceInterval: const Duration(minutes: 9));
    expect(
      DiveFieldAdapter().extractValue(DiveField.surfaceInterval, stored),
      const Duration(minutes: 9),
    );
  });

  test('the Buddy column follows the role order it is given (issue #5938)', () {
    final epoch = DateTime(2026);
    BuddyWithRole person(String name, String roleId) => BuddyWithRole(
      buddy: Buddy(id: name, name: name, createdAt: epoch, updatedAt: epoch),
      roles: [DiveRole.synthetic(roleId)],
    );
    final withPeople = dive.copyWith(
      buddies: [
        person('Heidi', DiveRole.otherDiverId),
        person('Jolene', DiveRole.buddyId),
      ],
    );
    expect(
      DiveFieldAdapter(
        roleRanks: const {DiveRole.buddyId: 0, DiveRole.otherDiverId: 1},
      ).extractValue(DiveField.buddy, withPeople),
      'Jolene, Heidi',
    );
  });

  test('other fields delegate to extractFromDive', () {
    expect(DiveFieldAdapter().extractValue(DiveField.maxDepth, dive), 23.4);
  });

  test('table config converts without changing columns, widths or sort', () {
    final config = TableViewConfig(
      columns: [
        TableColumnConfig(
          field: DiveField.diveNumber,
          isPinned: true,
          width: 70,
        ),
        TableColumnConfig(field: DiveField.maxDepth, width: 91),
      ],
      sortField: DiveField.maxDepth,
      sortAscending: false,
    );
    expect(config.toEntityConfig().toJson(), config.toJson());
  });
}
