import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// ESOT carried by a chain of dives, after DMAC 35 Rev. 1.
///
/// Between dives the dose recovers as `dose * e^(-r * s^texp * t)`, with t the
/// interval in hours and texp the chain's total exposure hours, so a long
/// chain recovers more slowly. An interval of [resetInterval] or more ends the
/// chain: the dose, its exposure and its flags all return to zero.
class EsotDose extends Equatable {
  /// ESOT carried, in minutes.
  final double dose;

  /// Exposure hours of every dive in the chain (texp).
  final double exposureHours;

  /// Whether a dive in the chain had no oxygen data, so the true dose may be
  /// higher.
  final bool isMinimum;

  /// Whether a rebreather dive is in the chain.
  final bool includesRebreather;

  const EsotDose({
    required this.dose,
    required this.exposureHours,
    this.isMinimum = false,
    this.includesRebreather = false,
  });

  /// No dose and no chain.
  static const EsotDose zero = EsotDose(dose: 0, exposureHours: 0);

  /// The recovery rate constant r.
  static const double recoveryR = 0.439;

  /// The recovery slowing base s.
  static const double recoveryS = 0.906;

  /// The most ESOT for a single exposure, and the first day's cap.
  static const double singleExposureLimit = 660;

  /// The rest that ends a chain.
  static const Duration resetInterval = Duration(hours: 12);

  /// The dose after [interval] at the surface.
  EsotDose afterInterval(Duration interval) {
    if (interval >= resetInterval) return zero;
    if (interval <= Duration.zero) return this;
    final hours = interval.inSeconds / 3600.0;
    final rate = recoveryR * math.pow(recoveryS, exposureHours);
    return copyWith(dose: dose * math.exp(-rate * hours));
  }

  /// The dose after a dive of [exposure] that added [esot]. [unknownDose]
  /// marks a dive whose oxygen was not known; [rebreather] a rebreather dive.
  EsotDose plusDive({
    required double esot,
    required Duration exposure,
    bool unknownDose = false,
    bool rebreather = false,
  }) {
    return EsotDose(
      dose: dose + esot,
      exposureHours: exposureHours + exposure.inSeconds / 3600.0,
      isMinimum: isMinimum || unknownDose,
      includesRebreather: includesRebreather || rebreather,
    );
  }

  EsotDose copyWith({
    double? dose,
    double? exposureHours,
    bool? isMinimum,
    bool? includesRebreather,
  }) {
    return EsotDose(
      dose: dose ?? this.dose,
      exposureHours: exposureHours ?? this.exposureHours,
      isMinimum: isMinimum ?? this.isMinimum,
      includesRebreather: includesRebreather ?? this.includesRebreather,
    );
  }

  @override
  List<Object?> get props => [
    dose,
    exposureHours,
    isMinimum,
    includesRebreather,
  ];
}
