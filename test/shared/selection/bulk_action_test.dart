import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

void main() {
  BulkAction build({
    int minCount = 1,
    int? maxCount,
    bool alwaysEnabled = false,
  }) => BulkAction(
    id: 'merge',
    icon: Icons.merge_type,
    label: 'Merge',
    minCount: minCount,
    maxCount: maxCount,
    alwaysEnabled: alwaysEnabled,
    onInvoke: () => BulkActionOutcome.completed,
  );

  group('BulkAction.isEnabledFor', () {
    test('an isEnabled predicate can veto an otherwise valid selection', () {
      final action = BulkAction(
        id: 'retire',
        icon: Icons.archive,
        label: 'Retire',
        onInvoke: () => BulkActionOutcome.completed,
        isEnabled: (ids) => ids.every((id) => id.startsWith('active-')),
      );
      expect(action.isEnabledForSelection(2, {'active-1', 'active-2'}), isTrue);
      expect(
        action.isEnabledForSelection(2, {'active-1', 'retired-2'}),
        isFalse,
        reason: 'a mixed selection must not enable a uniform-only action',
      );
    });

    test('isEnabled cannot rescue a count that is already invalid', () {
      final action = BulkAction(
        id: 'merge',
        icon: Icons.merge_type,
        label: 'Merge',
        minCount: 2,
        onInvoke: () => BulkActionOutcome.completed,
        isEnabled: (ids) => true,
      );
      expect(action.isEnabledForSelection(1, {'a'}), isFalse);
    });

    test('defaults to non-destructive and not always enabled', () {
      final action = build();
      expect(action.isDestructive, isFalse);
      expect(action.alwaysEnabled, isFalse);
    });
  });
}
