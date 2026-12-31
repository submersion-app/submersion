import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart' as db;

/// `certifications.is_archived` (v438, issue #5601) travels in the row JSON.
void main() {
  test('an archived certification survives the JSON round trip', () {
    const cert = db.Certification(
      id: 'c1',
      name: 'CMAS 1 Star',
      agency: 'cmas',
      notes: '',
      createdAt: 1,
      updatedAt: 1,
      isArchived: true,
      showInPassport: false,
    );
    final json = cert.toJson();
    expect(json['isArchived'], isTrue);
    expect(db.Certification.fromJson(json).isArchived, isTrue);
    expect(db.Certification.fromJson(json).showInPassport, isFalse);
  });
}
