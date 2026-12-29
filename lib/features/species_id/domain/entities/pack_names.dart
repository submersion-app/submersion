import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';

/// The pack's `names.json` (issue #5448): common names in the app's other
/// languages for the candidates outside the built-in catalogue, by GBIF key
/// and language code. English stays in [PackCandidate.commonName], and a
/// catalogue candidate takes the app's own translation, so neither is here.
class PackNames extends Equatable {
  const PackNames(this.byKey);

  /// A pack without names: every candidate keeps its English name.
  static const PackNames empty = PackNames({});

  final Map<int, Map<String, String>> byKey;

  /// The name of candidate [gbifKey] in [languageCode] (`de`, `zh`), or
  /// null when the pack has none.
  String? nameFor(int gbifKey, String languageCode) =>
      byKey[gbifKey]?[languageCode];

  PackNames copyWith({Map<int, Map<String, String>>? byKey}) =>
      PackNames(byKey ?? this.byKey);

  @override
  List<Object?> get props => [byKey];
}

/// Reads a pack's `names.json`. Throws [PackManifestException] when it is
/// not an object of candidate keys to objects of names; a single name that
/// is not text, or is empty, is skipped.
PackNames parsePackNames(String source) {
  final Object? json;
  try {
    json = jsonDecode(source);
  } on FormatException catch (e) {
    throw PackManifestException(PackManifestFailure.malformed, e.message);
  }
  if (json is! Map) {
    throw const PackManifestException(
      PackManifestFailure.malformed,
      'names is not an object',
    );
  }
  final byKey = <int, Map<String, String>>{};
  for (final MapEntry(:key, :value) in json.entries) {
    final gbifKey = int.tryParse('$key');
    if (gbifKey == null || value is! Map) {
      throw PackManifestException(
        PackManifestFailure.malformed,
        'names entry $key is not a candidate key with names',
      );
    }
    final names = <String, String>{
      for (final MapEntry(key: language, value: name) in value.entries)
        if (name is String && name.isNotEmpty) '$language': name,
    };
    if (names.isNotEmpty) byKey[gbifKey] = Map.unmodifiable(names);
  }
  return PackNames(Map.unmodifiable(byKey));
}

/// [candidate]'s name in [languageCode]: the pack's name for it, else its
/// English common name (which is its scientific name when it has none).
/// [languageCode] is a language code such as `AppLocalizations.localeName`
/// gives (`de`, `zh`).
String localizedCandidateName(
  PackCandidate candidate,
  PackNames names,
  String languageCode,
) => names.nameFor(candidate.gbifKey, languageCode) ?? candidate.commonName;
