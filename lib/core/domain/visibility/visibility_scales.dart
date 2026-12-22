import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';

/// A diver's visibility scales, one per water type (issue #5212).
///
/// Ten metres is excellent in a lake and middling in the sea, so one scale
/// cannot label both. A dive is labelled on the scale for its water type; a
/// dive with no water type uses [salt], the scale every diver had before
/// this split.
class VisibilityScales {
  final VisibilityScale salt;
  final VisibilityScale fresh;
  final VisibilityScale brackish;

  const VisibilityScales({
    required this.salt,
    required this.fresh,
    required this.brackish,
  });

  /// One scale for every water type, as before the split.
  const VisibilityScales.uniform(VisibilityScale scale)
    : salt = scale,
      fresh = scale,
      brackish = scale;

  /// The scale a dive of [type] is labelled on. Null, an unknown water type,
  /// is [salt].
  VisibilityScale forWaterType(WaterType? type) => switch (type) {
    null || WaterType.salt => salt,
    WaterType.fresh => fresh,
    WaterType.brackish => brackish,
  };

  /// Whether every water type reads on the same scale, as before the split.
  bool get isUniform => fresh == salt && brackish == salt;

  /// Resolves a fresh or brackish preference against [salt].
  ///
  /// A null [preset] is "Same as salt". A custom preset whose thresholds are
  /// missing or invalid also falls back to [salt] rather than to Tropical:
  /// a broken override degrades to what the diver had before setting it.
  static VisibilityScale resolveOverride({
    required VisibilityScale salt,
    required VisibilityScalePreset? preset,
    double? excellentM,
    double? goodM,
    double? moderateM,
  }) {
    if (preset == null) return salt;
    if (preset != VisibilityScalePreset.custom) {
      return VisibilityScale.forPreset(preset);
    }
    if (excellentM == null || goodM == null || moderateM == null) return salt;
    final candidate = VisibilityScale(
      excellentAtOrAboveM: excellentM,
      goodAtOrAboveM: goodM,
      moderateAtOrAboveM: moderateM,
    );
    return candidate.isValid ? candidate : salt;
  }

  @override
  bool operator ==(Object other) =>
      other is VisibilityScales &&
      other.salt == salt &&
      other.fresh == fresh &&
      other.brackish == brackish;

  @override
  int get hashCode => Object.hash(salt, fresh, brackish);

  @override
  String toString() =>
      'VisibilityScales(salt: $salt, fresh: $fresh, brackish: $brackish)';
}
