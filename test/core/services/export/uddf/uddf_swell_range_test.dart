import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/services/export/uddf/uddf_swell_range.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:xml/xml.dart';

/// A swell band pick in UDDF (issue #5197), as visibility's (issue #3226).
void main() {
  Dive dive(String id, {double? height, double? min, double? max}) => Dive(
    id: id,
    dateTime: DateTime.utc(2026, 1, 1),
    swellHeight: height,
    swellMinMeters: min,
    swellMaxMeters: max,
  );

  XmlElement written(List<Dive> dives) {
    final builder = XmlBuilder();
    builder.element('root', nest: () => UddfSwellRange.write(builder, dives));
    return builder.buildDocument().rootElement;
  }

  test('writes one dive ref per range dive, open ends omitted', () {
    final root = written([
      dive('a', min: 0.5, max: 1.25),
      dive('b', min: 1.25),
      dive('c', height: 0.8),
      dive('d'),
    ]);
    expect(root.findElements('swellranges'), hasLength(1));
    final refs = root
        .findAllElements('dive')
        .map((e) => e.getAttribute('ref'))
        .toList();
    expect(refs, ['dive_a', 'dive_b']);
    final b = root.findAllElements('dive').last;
    expect(b.getAttribute('min'), '1.25');
    expect(b.getAttribute('max'), isNull);
  });

  test('writes nothing when no dive has a range', () {
    expect(written([dive('c', height: 0.8)]).children, isEmpty);
  });

  test('parse round-trips and drops unreadable entries', () {
    final block = XmlDocument.parse(
      '<swellranges>'
      '<dive ref="dive_a" min="0.5" max="1.25"/>'
      '<dive ref="dive_b" max="0.1"/>'
      '<dive ref="dive_c" min="1.25" max="0.5"/>'
      '<dive ref="dive_e" min="abc" max="1"/>'
      '<dive min="1"/>'
      '</swellranges>',
    ).rootElement;
    expect(UddfSwellRange.parse(block), {
      'dive_a': const MetreRange(minM: 0.5, maxM: 1.25),
      'dive_b': const MetreRange(maxM: 0.1),
    });
  });

  test('apply sets the importer keys unless the dive has a height', () {
    final plain = <String, dynamic>{};
    UddfSwellRange.apply(plain, const MetreRange(minM: 0.5, maxM: 1.25));
    expect(plain['swellMinMeters'], 0.5);
    expect(plain['swellMaxMeters'], 1.25);

    final measured = <String, dynamic>{'swellHeight': 0.8};
    UddfSwellRange.apply(measured, const MetreRange(minM: 0.5));
    expect(measured.containsKey('swellMinMeters'), isFalse);
  });
}
