import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Which swell input the editor shows (issue #5197).
enum SwellInputMode { range, precise }

/// A dive's swell as stored: at most one of a height or a band's range.
class StoredSwell {
  final double? meters;
  final MetreRange? range;

  const StoredSwell({this.meters, this.range});

  static const none = StoredSwell();

  /// [dive]'s stored shape. A height beside a range (an older device's
  /// sync) reads as the height, as everywhere else.
  factory StoredSwell.of(Dive dive) => StoredSwell(
    meters: dive.swellHeight,
    range: dive.swellHeight == null ? dive.swellRange : null,
  );

  bool get isEmpty => meters == null && range == null;

  /// [dive] holding exactly this swell: a height clears a range and a range
  /// clears a height.
  Dive writeTo(Dive dive) => dive.copyWith(
    swellHeight: meters,
    clearSwellHeight: meters == null,
    swellMinMeters: range?.minM,
    clearSwellMinMeters: range?.minM == null,
    swellMaxMeters: range?.maxM,
    clearSwellMaxMeters: range?.maxM == null,
  );

  /// The input a dive opens in: the shape it was saved in, or null for no
  /// swell, so the caller falls back to the remembered mode.
  SwellInputMode? get naturalMode {
    if (meters != null) return SwellInputMode.precise;
    if (range != null) return SwellInputMode.range;
    return null;
  }

  /// The input to remember after saving this.
  SwellInputMode? get modeToRemember => naturalMode;

  @override
  bool operator ==(Object other) =>
      other is StoredSwell && other.meters == meters && other.range == range;

  @override
  int get hashCode => Object.hash(meters, range);

  @override
  String toString() => 'StoredSwell($meters, $range)';
}
