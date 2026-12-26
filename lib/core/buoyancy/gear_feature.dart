import 'package:equatable/equatable.dart';
import 'package:submersion/core/buoyancy/gear_buoyancy_traits.dart';
import 'package:submersion/core/constants/enums.dart';

final RegExp _thicknessPattern = RegExp(r'(\d+(?:\.\d+)?)\s*mm');

/// A name that says a pair of shorts is cloth rather than neoprene (#5548):
/// board, tech, cargo or swim shorts, in one word or two ("Boardshorts"),
/// and the German "Badeshorts".
final RegExp _clothShortsName = RegExp(
  r'\b(?:board|tech|cargo|swim|bade)[\s-]*shorts\b',
);

/// Parses explicit suit thickness values in millimeters.
///
/// Accepts a single number with optional `mm` (`5`, `5mm`, `5.5 mm`) or
/// multi-panel suit formats where the first number is the primary thickness
/// (`8/7/6`, `8/7`, `4,3`, `6-3`, `6/5/4mm`).
final RegExp _explicitThicknessPattern = RegExp(
  r'^\s*(\d+(?:\.\d+)?)(?:\s*(?:mm|[/,\-]\s*\d+(?:\.\d+)?(?:\s*mm)?).*)?\s*$',
);

/// One equipment item as the prediction engine sees it: a feature with a
/// prior buoyancy term (lead-equivalent kg) and a prior strength (ridge
/// lambda, in virtual observations).
///
/// Priors come from user-entered metadata when present (strong), otherwise
/// from type defaults (weak). The engine's learned coefficient converges
/// away from the prior as real dives accumulate.
class GearFeature extends Equatable {
  final String id;
  final String label;
  final double priorKg;
  final double priorStrength;
  final double dryMassKg;
  final bool hasUserSpec;

  const GearFeature({
    required this.id,
    required this.label,
    required this.priorKg,
    required this.priorStrength,
    required this.dryMassKg,
    this.hasUserSpec = false,
  });

  static const double _metadataStrength = 8.0;
  static const double _attributeStrength = 4.0;
  static const double _typeDefaultStrength = 2.0;

  /// Builds a feature from equipment fields. Throws [ArgumentError] for
  /// [EquipmentType.weights] (lead is the predicted quantity) and
  /// [EquipmentType.tank] (tanks are modeled from the tank list).
  ///
  /// The prior is resolved through a strict ladder:
  /// 1. Explicit [buoyancyKg] -> strength 8.0 (user told us the answer),
  ///    unless [buoyancyIsEstimate]: a figure borrowed from a similar
  ///    catalogue model (issue #5145) is evidence, not the answer, and takes
  ///    the attribute tier's strength 4.0.
  /// 2. Attribute-derived physics prior from [traits] -> strength 4.0.
  /// 3. Legacy thickness parsed from [thickness]/[size]/[name] strings
  ///    (wetsuits only) -> strength 4.0 (parsed text carries real info).
  /// 4. Flat type default -> strength 2.0.
  factory GearFeature.fromEquipment({
    required String id,
    required EquipmentType type,
    required String name,
    String? size,
    String? thickness,
    double? buoyancyKg,
    double? weightKg,
    GearBuoyancyTraits? traits,
    bool buoyancyIsEstimate = false,
  }) {
    if (type == EquipmentType.weights || type == EquipmentType.tank) {
      throw ArgumentError('EquipmentType.${type.name} is not a gear feature');
    }

    final double prior;
    final double strength;
    final bool hasUserSpec;
    // Numeric equipment attributes are parsed with double.tryParse, which has
    // no finiteness guard, so a value like 1e309 arrives here as Infinity.
    // Non-finite user numbers are treated as absent, never as a spec.
    final userBuoyancy = _finiteOrNull(buoyancyKg);
    if (userBuoyancy != null && buoyancyIsEstimate) {
      prior = userBuoyancy;
      strength = _attributeStrength;
      hasUserSpec = false;
    } else if (userBuoyancy != null) {
      prior = userBuoyancy;
      strength = _metadataStrength;
      hasUserSpec = true;
    } else if (type == EquipmentType.shorts &&
        traits?.shortsType == null &&
        _clothShortsName.hasMatch(name.toLowerCase())) {
      // Shorts (#5548) with no kind stored but named board, tech, cargo or
      // swim shorts are cloth, so they add no lift; the name is the only
      // signal, as it is for a thickness. A stored kind wins over it.
      prior = 0.0;
      strength = _attributeStrength;
      hasUserSpec = false;
    } else {
      hasUserSpec = false;
      final attributed = _attributePrior(type, traits);
      if (attributed != null) {
        prior = attributed;
        strength = _attributeStrength;
      } else {
        final legacyMm =
            type == EquipmentType.wetsuit ||
                type == EquipmentType.vest ||
                type == EquipmentType.shorts
            ? _legacyWetsuitThicknessMm(name, size, thickness)
            : null;
        if (legacyMm != null) {
          // A thickness parsed from free text carries real information, so
          // it gets the same intermediate trust as attribute-derived priors.
          // A vest (#3108) imported as "7mm ice vest" reads the same way, at
          // its torso-only rate.
          // Shorts (#5548) named "1.5mm Xspan shorts" read as neoprene, the
          // only kind sold by the millimetre.
          prior = switch (type) {
            EquipmentType.vest => _vestPrior(legacyMm, traits?.hooded),
            EquipmentType.shorts => _neopreneShortsPrior(legacyMm),
            _ => legacyMm.clamp(0.0, 10.0),
          };
          strength = _attributeStrength;
        } else {
          prior = _typeDefault(type);
          strength = _typeDefaultStrength;
        }
      }
    }

    return GearFeature(
      id: id,
      label: name,
      priorKg: prior,
      priorStrength: strength,
      dryMassKg: _finiteOrNull(weightKg) ?? _typeDryMass(type),
      hasUserSpec: hasUserSpec,
    );
  }

  /// Physics-informed prior from equipment attributes, or null when the
  /// item's attributes say nothing useful for its type. Factor values are
  /// normative from the design spec; unknown choice keys (future catalog
  /// additions) fall through to the absent branch and never throw.
  static double? _attributePrior(EquipmentType type, GearBuoyancyTraits? t) {
    if (t == null) return null;
    final mm = _effectiveThicknessMm(t);
    switch (type) {
      case EquipmentType.wetsuit:
        if (mm == null) return null;
        return (mm * _suitStyleFactor(t.suitStyle)).clamp(0.0, 10.0);
      case EquipmentType.drysuit:
        return switch (t.shellMaterial) {
          'neoprene' => 13.0,
          'crushed_neoprene' => 11.0,
          'trilaminate' => 9.0,
          'vulcanized_rubber' => 9.0,
          _ => null,
        };
      case EquipmentType.hood:
        if (mm == null) return null;
        return (_hoodKgPerMm * mm).clamp(0.0, 2.0);
      // A vest (#3108) covers the torso only: about a third of a full suit's
      // neoprene, below the shorty's 0.55 because it has no legs or sleeves.
      // An attached hood adds what a separate hood of that thickness would.
      case EquipmentType.vest:
        if (mm == null) return null;
        return _vestPrior(mm, t.hooded);
      // Shorts (#5548) cover the hips and thighs: a few panels of neoprene,
      // well under half the vest's torso. Tech and board shorts are cloth or
      // cordura, so they add no lift whatever thickness is recorded; with no
      // kind stated, a thickness reads as neoprene, the only kind sold by
      // the millimetre.
      case EquipmentType.shorts:
        if (t.shortsType == 'tech' || t.shortsType == 'board') return 0.0;
        if (mm == null) return null;
        return _neopreneShortsPrior(mm);
      case EquipmentType.gloves:
        if (mm == null) return null;
        return (0.06 * mm * _gloveTypeFactor(t.gloveType)).clamp(0.0, 2.0);
      case EquipmentType.boots:
        if (mm == null) return null;
        return (0.12 * mm).clamp(0.0, 2.0);
      // Socks (#2900). A drysuit sock sits inside the suit's air, so it
      // shifts lead by a notch whatever its loft. A neoprene sock is half a
      // boot of the same thickness, with no sole, and a thickness with no
      // stated kind is read as neoprene: only neoprene is sold by the mm.
      // The 15 mm thickness clamp already bounds it at 0.9 kg.
      case EquipmentType.socks:
        if (t.sockType == 'drysuit') return 0.05;
        if (mm == null) return null;
        return 0.06 * mm;
      // The drysuit layers (#1537). Undergarments are rated by warmth rather
      // than by millimetres, so the ladder reads insulationLevel instead of
      // thickness. The undersuit range is the delta a drysuit diver actually
      // feels between a summer and a winter garment; note the drysuit's own
      // 10 kg default already assumes a mid-weight undersuit inside it, so
      // these terms are deliberately modest rather than a second full suit.
      case EquipmentType.undersuit:
        return switch (t.insulationLevel) {
          'light' => 0.7,
          'mid' => 1.5,
          'heavy' => 2.5,
          'extreme' => 3.5,
          _ => null,
        };
      // A base layer traps far less air than the lofted garment over it: it
      // shifts lead by a notch, not by a kilogram.
      case EquipmentType.baselayer:
        return switch (t.insulationLevel) {
          'light' => 0.1,
          'mid' => 0.2,
          'heavy' => 0.4,
          'extreme' => 0.5,
          _ => null,
        };
      case EquipmentType.bcd:
        // Unknown/future style keys map to null (no signal) so they fall
        // through to the type default rather than claiming attribute-level
        // strength off the switch's fallback.
        final styleOffset = switch (t.bcdStyle) {
          'jacket' => 0.5,
          'back_inflate' => 0.0,
          'wing' => -0.5,
          'sidemount' => -0.3,
          _ => null,
        };
        // Lift capacity is physically non-negative; a signed or non-finite
        // value from the free numeric field is not a usable signal.
        final rawLift = t.liftCapacityKg;
        final lift = (rawLift != null && rawLift.isFinite && rawLift > 0)
            ? rawLift
            : 0.0;
        if (styleOffset == null && lift == 0.0) return null;
        // An absent or unknown style contributes the absent-style base.
        final base = styleOffset ?? -0.5;
        final bladder = 0.01 * lift;
        return (base + bladder).clamp(-2.0, 2.0);
      default:
        return null;
    }
  }

  /// Area-weighted panel blend: torso (thickest, written first) 0.5 + mean
  /// of the remaining panels 0.5. Single panel is itself. Clamped [0,15] mm.
  static double? _effectiveThicknessMm(GearBuoyancyTraits t) {
    final panels = t.panelThicknessesMm;
    double? mm;
    if (panels.length > 1) {
      final rest = panels.sublist(1);
      final restMean = rest.reduce((a, b) => a + b) / rest.length;
      mm = panels.first * 0.5 + restMean * 0.5;
    } else if (panels.length == 1) {
      mm = panels.first;
    } else {
      mm = t.primaryThicknessMm;
    }
    // A non-finite mm (NaN survives clamp, and either poisons predictions)
    // means no usable thickness signal.
    if (mm == null || !mm.isFinite) return null;
    return mm.clamp(0.0, 15.0);
  }

  /// The value when it is a finite number, else null. Numeric equipment
  /// attributes are user-entered via double.tryParse (no finiteness guard),
  /// so NaN/Infinity must be filtered before reaching the prediction math.
  static double? _finiteOrNull(double? v) =>
      (v != null && v.isFinite) ? v : null;

  // Lift per millimetre of neoprene: a hood's, and a torso-only vest's.
  static const double _hoodKgPerMm = 0.10;
  static const double _vestKgPerMm = 0.35;
  static const double _shortsKgPerMm = 0.15;

  /// A vest's lift for [mm] of neoprene, with the hood's when [hooded].
  static double _neopreneShortsPrior(double mm) =>
      (_shortsKgPerMm * mm).clamp(0.0, 1.5);

  static double _vestPrior(double mm, bool? hooded) {
    final hood = hooded == true ? _hoodKgPerMm * mm : 0.0;
    return (_vestKgPerMm * mm + hood).clamp(0.0, 5.0);
  }

  static double _suitStyleFactor(String? style) => switch (style) {
    'semi_dry' => 1.1,
    'two_piece' => 1.35,
    'shorty' => 0.55,
    _ => 1.0,
  };

  // Relative to a five-finger wet glove of the same thickness. Coverage
  // drives the wet variants; the dry, liner and utility styles are not
  // closed-cell neoprene, so they displace far less for the same build.
  static double _gloveTypeFactor(String? gloveType) => switch (gloveType) {
    'three_finger' => 1.1,
    'mitt' => 1.15,
    'dry' => 0.5,
    'dry_liner' => 0.3,
    'utility' => 0.3,
    _ => 1.0,
  };

  static double? _legacyWetsuitThicknessMm(
    String name,
    String? size,
    String? thickness,
  ) =>
      _parseThicknessMm(thickness ?? '', _explicitThicknessPattern) ??
      _parseThicknessMm(size ?? '', _thicknessPattern) ??
      _parseThicknessMm(name, _thicknessPattern);

  static double _typeDefault(EquipmentType type) => switch (type) {
    EquipmentType.wetsuit => 4.0,
    EquipmentType.drysuit => 10.0,
    // An unrated undergarment is assumed mid-weight, which is what the
    // drysuit default above already assumes is inside it.
    EquipmentType.undersuit => 1.5,
    EquipmentType.baselayer => 0.2,
    EquipmentType.bcd => -0.5,
    EquipmentType.hood => 0.3,
    EquipmentType.vest => 1.0,
    // Unrated shorts (#5548) are assumed thin neoprene.
    EquipmentType.shorts => 0.2,
    EquipmentType.gloves => 0.2,
    EquipmentType.boots => 0.4,
    EquipmentType.socks => 0.15,
    // Stated rather than left to the fallthrough, which already returns 0.0:
    // gear twins (v175) make this a case readers will look for.
    EquipmentType.computer => 0.0,
    _ => 0.0,
  };

  static double _typeDryMass(EquipmentType type) => switch (type) {
    EquipmentType.wetsuit => 2.0,
    EquipmentType.drysuit => 3.0,
    EquipmentType.undersuit => 1.5,
    EquipmentType.baselayer => 0.4,
    EquipmentType.socks => 0.1,
    EquipmentType.vest => 0.8,
    EquipmentType.shorts => 0.3,
    EquipmentType.bcd => 3.5,
    // Rig accessories (#1877) weigh a fraction of the 0.5 kg fallthrough, and
    // divers log several. The weight pocket is the empty pouch: the lead
    // inside it is a Weights item of its own.
    EquipmentType.tankBand => 0.2,
    EquipmentType.weightPocket => 0.3,
    EquipmentType.gearPocket => 0.2,
    // A wrist computer's dry mass is negligible against the rig, and gear
    // twins (v175) put one on every downloaded dive: the 0.5 kg fallthrough
    // would move every diver's buoyancy by that much per computer. An explicit
    // dry_weight_kg attribute still wins, so a bulky console can be modeled.
    EquipmentType.computer => 0.0,
    // A bag (#2952) carries gear to the dive and is rarely in the water with
    // it: a roller in a dive's gear list must not add the fallthrough's
    // 0.5 kg. A catch bag that does go down can still be given a weight.
    EquipmentType.bag => 0.0,
    // A fill card (#6093) never goes in the water.
    EquipmentType.fillCard => 0.0,
    _ => 0.5,
  };

  static double? _parseThicknessMm(String text, RegExp pattern) {
    final match = pattern.firstMatch(text);
    return match != null ? double.tryParse(match.group(1)!) : null;
  }

  @override
  List<Object?> get props => [
    id,
    label,
    priorKg,
    priorStrength,
    dryMassKg,
    hasUserSpec,
  ];
}
