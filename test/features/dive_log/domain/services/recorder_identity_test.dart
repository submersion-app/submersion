import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/services/recorder_identity.dart';

void main() {
  RecorderRelation relate(RecorderIdentity a, RecorderIdentity b) {
    final there = relateRecorders([a], [b]);
    expect(relateRecorders([b], [a]), there);
    return there;
  }

  test('one registered computer, or one serial, is the same', () {
    expect(
      relate(
        const RecorderIdentity(computerId: 'c1', model: 'Perdix 2'),
        const RecorderIdentity(computerId: 'c1'),
      ),
      RecorderRelation.same,
    );
    expect(
      relate(
        const RecorderIdentity(computerId: 'c1', serial: 'AB 12'),
        const RecorderIdentity(computerId: 'c2', serial: 'AB 12'),
      ),
      RecorderRelation.same,
    );
  });

  test('two units of one model differ by serial', () {
    expect(
      relate(
        const RecorderIdentity(model: 'Perdix 2', serial: '1111'),
        const RecorderIdentity(model: 'Perdix 2', serial: '2222'),
      ),
      RecorderRelation.different,
    );
  });

  test('one model without serials counts as the same computer', () {
    expect(
      relate(
        const RecorderIdentity(computerId: 'c1', model: 'Perdix 2'),
        const RecorderIdentity(model: 'Shearwater Perdix 2'),
      ),
      RecorderRelation.same,
    );
  });

  test('one model registered twice is the same while a serial is missing', () {
    for (final serial in [null, ' ', 'AB 12']) {
      expect(
        relate(
          const RecorderIdentity(computerId: 'c1', model: 'Perdix 2'),
          RecorderIdentity(
            computerId: 'c2',
            model: 'Shearwater Perdix 2',
            serial: serial,
          ),
        ),
        RecorderRelation.same,
        reason: 'serial "$serial"',
      );
    }
  });

  test('two registered computers stay two when a model is missing', () {
    expect(
      relate(
        const RecorderIdentity(computerId: 'c1', model: 'Perdix 2'),
        const RecorderIdentity(computerId: 'c2'),
      ),
      RecorderRelation.different,
    );
  });

  test('two models are different computers', () {
    expect(
      relate(
        const RecorderIdentity(model: 'Nerd 2'),
        const RecorderIdentity(model: 'Petrel 3'),
      ),
      RecorderRelation.different,
    );
  });

  test('a side that names nothing is unknown', () {
    expect(
      relate(const RecorderIdentity(model: 'Nerd 2'), const RecorderIdentity()),
      RecorderRelation.unknown,
    );
    expect(
      relateRecorders(const [], const [RecorderIdentity(model: 'Nerd 2')]),
      RecorderRelation.unknown,
    );
  });

  test('one shared computer among several sources is enough', () {
    expect(
      relateRecorders(
        const [RecorderIdentity(computerId: 'c1')],
        const [
          RecorderIdentity(computerId: 'c2'),
          RecorderIdentity(computerId: 'c1'),
        ],
      ),
      RecorderRelation.same,
    );
  });
}
