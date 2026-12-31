import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/agent_access/data/documents/training_documents.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';

/// An agent reads what a course cost (issue #5912).
void main() {
  Course course({double? cost, String? costCurrency}) => Course(
    id: 'k1',
    diverId: 'd1',
    name: 'Rescue',
    agency: 'padi',
    startDate: DateTime(2026, 3, 3),
    cost: cost,
    costCurrency: costCurrency,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('lists the cost and its currency', () {
    final doc = courseDocument(course(cost: 450.5, costCurrency: 'EUR'));
    expect(doc['cost'], 450.5);
    expect(doc['cost_currency'], 'EUR');
  });

  test('a course with no cost lists nulls', () {
    final doc = courseDocument(course());
    expect(doc.containsKey('cost'), isTrue);
    expect(doc['cost'], isNull);
    expect(doc['cost_currency'], isNull);
  });
}
