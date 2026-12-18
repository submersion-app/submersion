import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';

/// A species tag as the viewer shows it: enough to render a chip and to
/// localize the name at display time (built-ins resolve through their id).
class SpeciesTagChip extends Equatable {
  final String speciesId;
  final String storedName;
  final SpeciesCategory category;
  final bool isBuiltIn;

  /// The app applied the tag and the diver has not confirmed it yet (issue
  /// #4727): drawn apart from the diver's own tags.
  final bool unconfirmed;

  /// The species this stored tag had before a sitting changed it to
  /// [speciesId] (issue #5884), so Save rewrites the tag instead of deleting
  /// it and tagging again. Null for a tag as stored and for a new one.
  final String? changedFrom;

  /// A changed tag whose new species the photo has stored as well: Save
  /// merges the two tags instead of removing the stored one.
  final bool mergesStored;

  const SpeciesTagChip({
    required this.speciesId,
    required this.storedName,
    required this.category,
    required this.isBuiltIn,
    this.unconfirmed = false,
    this.changedFrom,
    this.mergesStored = false,
  });

  SpeciesTagChip copyWith({
    String? speciesId,
    String? storedName,
    SpeciesCategory? category,
    bool? isBuiltIn,
    bool? unconfirmed,
    String? changedFrom,
    bool clearChangedFrom = false,
    bool? mergesStored,
  }) {
    return SpeciesTagChip(
      speciesId: speciesId ?? this.speciesId,
      storedName: storedName ?? this.storedName,
      category: category ?? this.category,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      unconfirmed: unconfirmed ?? this.unconfirmed,
      changedFrom: clearChangedFrom ? null : changedFrom ?? this.changedFrom,
      mergesStored: mergesStored ?? this.mergesStored,
    );
  }

  @override
  List<Object?> get props => [
    speciesId,
    storedName,
    category,
    isBuiltIn,
    unconfirmed,
    changedFrom,
    mergesStored,
  ];
}
