import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart'
    show DivePlanState;
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/presentation/providers/max_segment_duration_provider.dart';
import 'package:submersion/features/planner/presentation/widgets/max_duration_hint.dart';

import '../../helpers/test_app.dart';

// The editor's max-duration hint (#5426), fed a fixed result.

const _air = GasMix(o2: 21, he: 0);

final _segment = PlanSegment.hold(
  id: 'bottom',
  depth: 20,
  durationMinutes: 20,
  tankId: 'bg',
  gasMix: _air,
);

Widget _harness(
  MaxSegmentDuration result, {
  int currentMinutes = 20,
  ValueChanged<int>? onApply,
  MaxDurationRequest? request,
}) => testApp(
  locale: const Locale('en'),
  overrides: [
    maxSegmentDurationProvider.overrideWith((ref, _) async => result),
  ],
  child: MaxDurationHint(
    request: request ?? (segment: _segment, isNew: false, route: null),
    currentMinutes: currentMinutes,
    onApply: onApply ?? (_) {},
  ),
);

void main() {
  testWidgets('shows the maximum and the limit, and applies it', (
    tester,
  ) async {
    int? applied;
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.found,
          maxMinutes: 37,
          limit: SegmentGasBreach(SegmentGasLimit.reserve, 'nope'),
        ),
        onApply: (m) => applied = m,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Max. 37 min (reserve, --)'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    expect(applied, 37);
  });

  testWidgets('Apply is off when the field already holds the maximum', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.found,
          maxMinutes: 20,
          limit: SegmentGasBreach(SegmentGasLimit.minGas, 'nope'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = tester.widget<TextButton>(find.byType(TextButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('a field longer than the maximum warns and applies the '
      'shorter one', (tester) async {
    int? applied;
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.found,
          maxMinutes: 11,
          limit: SegmentGasBreach(SegmentGasLimit.bailoutReserve, 'nope'),
        ),
        currentMinutes: 13,
        onApply: (m) => applied = m,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Too long: max. 11 min (bailout reserve, --)'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    await tester.tap(find.text('Apply'));
    expect(applied, 11);
  });

  testWidgets('a maximum above the field is no warning', (tester) async {
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.found,
          maxMinutes: 37,
          limit: SegmentGasBreach(SegmentGasLimit.reserve, 'nope'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.warning_amber), findsNothing);
  });

  testWidgets('lists the notes', (tester) async {
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.found,
          maxMinutes: 60,
          limit: SegmentGasBreach(SegmentGasLimit.reserve, 'nope'),
          notes: [MaxDurationNote.cnsCritical, MaxDurationNote.decompression],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('At this duration: CNS over 100%, decompression required'),
      findsOneWidget,
    );
  });

  testWidgets('an exceeded limit shows an icon and the limit, no Apply', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.alreadyExceeded,
          limit: SegmentGasBreach(SegmentGasLimit.bailoutReserve, 'nope'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Gas limit already exceeded (bailout reserve, --)'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    expect(find.text('Apply'), findsNothing);
  });

  testWidgets('no limit within the cap has no Apply', (tester) async {
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(
          status: MaxSegmentDurationStatus.noLimit,
          maxMinutes: 600,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No gas limit within 600 min'), findsOneWidget);
    expect(find.text('Apply'), findsNothing);
  });

  testWidgets('a missing input says what is missing', (tester) async {
    await tester.pumpWidget(
      _harness(
        const MaxSegmentDuration(status: MaxSegmentDurationStatus.unknown),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The maximum duration needs a start pressure and a size on the '
        'cylinders',
      ),
      findsOneWidget,
    );
  });

  testWidgets('nothing for a segment that holds no time', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: MaxDurationHint(
          request: null,
          currentMinutes: 20,
          onApply: (_) {},
        ),
      ),
    );
    expect(find.byType(Text), findsNothing);
  });

  group('stateWithCandidate', () {
    final base = DivePlanState.empty().copyWith(
      segments: [
        _segment.copyWith(order: 0),
        _segment.copyWith(id: 'second', order: 1),
      ],
    );

    test('replaces the segment it edits, keeping its order', () {
      final edited = stateWithCandidate(base, (
        segment: _segment.copyWith(durationSeconds: 45 * 60, order: 9),
        isNew: false,
        route: null,
      ));
      final bottom = edited.segments.firstWhere((s) => s.id == 'bottom');
      expect(bottom.durationSeconds, 45 * 60);
      expect(bottom.order, 0);
      expect(edited.segments, hasLength(2));
    });

    test('appends a new segment after the last', () {
      final added = stateWithCandidate(base, (
        segment: _segment.copyWith(id: 'new'),
        isNew: true,
        route: null,
      ));
      expect(added.segments.last.id, 'new');
      expect(added.segments.last.order, 2);
    });
  });
}
