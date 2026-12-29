import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';

void main() {
  test('stored minutes map to their choice', () {
    expect(ChecklistRecheckPause.fromMinutes(0), ChecklistRecheckPause.off);
    expect(ChecklistRecheckPause.fromMinutes(5), ChecklistRecheckPause.min5);
    expect(ChecklistRecheckPause.fromMinutes(10), ChecklistRecheckPause.min10);
    expect(ChecklistRecheckPause.fromMinutes(15), ChecklistRecheckPause.min15);
    expect(ChecklistRecheckPause.fromMinutes(30), ChecklistRecheckPause.min30);
  });

  test('anything else reads as the default', () {
    for (final stored in [null, -1, 7, 999]) {
      expect(
        ChecklistRecheckPause.fromMinutes(stored),
        ChecklistRecheckPause.min10,
        reason: 'stored $stored',
      );
    }
  });

  test('off has no duration, the rest are minutes', () {
    expect(ChecklistRecheckPause.off.duration, isNull);
    expect(ChecklistRecheckPause.min5.duration, const Duration(minutes: 5));
    expect(ChecklistRecheckPause.min30.duration, const Duration(minutes: 30));
  });

  test('the default is 10 minutes', () {
    expect(ChecklistRecheckPause.defaultValue, ChecklistRecheckPause.min10);
  });
}
