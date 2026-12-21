import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';

import 'manifest_fixture.dart';

/// Taking the diver model into an installed pack of the same version
/// (issue #5887).
void main() {
  final installed = SpeciesPackManifest.parse(manifestJson());
  final withPeople = SpeciesPackManifest.parse(
    manifestJson((m) => addPeopleDetector(m)),
  );

  /// [withPeople] with its people model file's digest set to [sha].
  SpeciesPackManifest peopleAt(String sha) => SpeciesPackManifest.parse(
    manifestJson((m) {
      addPeopleDetector(m);
      final files = (m['files']! as List).cast<Map<String, Object?>>();
      files.firstWhere(
        (f) => f['name'] == 'detector-people.coreml.zip',
      )['sha256'] = sha;
    }),
  );

  test('a manifest adding the people block and model is taken in place', () {
    expect(installed.adoptableFrom(withPeople, engine: 'coreml'), isTrue);
  });

  test('and offers the diver model to a pack without one', () {
    expect(
      installed.offersPeopleModel(
        withPeople,
        engine: 'coreml',
        hasPeopleModel: false,
      ),
      isTrue,
    );
  });

  test('one that also changes a fish model is neither', () {
    final changed = SpeciesPackManifest.parse(
      manifestJson((m) {
        addPeopleDetector(m);
        final files = (m['files']! as List).cast<Map<String, Object?>>();
        files.firstWhere((f) => f['name'] == 'detector.coreml.zip')['sha256'] =
            'b' * 64;
      }),
    );

    expect(installed.adoptableFrom(changed, engine: 'coreml'), isFalse);
    expect(
      installed.offersPeopleModel(
        changed,
        engine: 'coreml',
        hasPeopleModel: false,
      ),
      isFalse,
    );
  });

  test('a pack holding the model listed is not offered it again', () {
    final mine = peopleAt('c' * 64);

    expect(
      mine.offersPeopleModel(
        peopleAt('c' * 64),
        engine: 'coreml',
        hasPeopleModel: true,
      ),
      isFalse,
    );
  });

  test('a changed people model is offered again', () {
    expect(
      peopleAt('c' * 64).offersPeopleModel(
        peopleAt('d' * 64),
        engine: 'coreml',
        hasPeopleModel: true,
      ),
      isTrue,
    );
    expect(
      peopleAt('c' * 64).adoptableFrom(peopleAt('d' * 64), engine: 'coreml'),
      isTrue,
    );
  });

  test('a manifest listing the model the pack lacks offers it', () {
    expect(
      withPeople.offersPeopleModel(
        withPeople,
        engine: 'coreml',
        hasPeopleModel: false,
      ),
      isTrue,
    );
  });

  test('no people detector for this engine offers nothing', () {
    expect(
      installed.offersPeopleModel(
        withPeople,
        engine: 'onnx',
        hasPeopleModel: false,
      ),
      isFalse,
    );
    expect(
      installed.offersPeopleModel(
        installed,
        engine: 'coreml',
        hasPeopleModel: false,
      ),
      isFalse,
    );
  });

  test('another pack version offers nothing', () {
    final newer = SpeciesPackManifest.parse(
      manifestJson((m) {
        addPeopleDetector(m);
        m['packVersion'] = '2099.01.01';
      }),
    );

    expect(
      installed.offersPeopleModel(
        newer,
        engine: 'coreml',
        hasPeopleModel: false,
      ),
      isFalse,
    );
  });
}
