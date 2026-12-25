import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// What has been used of a fill card and what a fill of it costs (issue
/// #6093). Worked out from the card and the tanks that name it every time,
/// and never stored: two devices could disagree about a stored count.
class FillCardUsage extends Equatable {
  const FillCardUsage({
    required this.capacity,
    required this.usedOnDives,
    required this.otherUsed,
    required this.pricePerFill,
    required this.currency,
  });

  /// The usage of [card], whose tanks on logged dives took [usedOnDives].
  factory FillCardUsage.of(EquipmentItem card, {required int usedOnDives}) {
    final capacity = card.fillCapacity;
    final price = card.purchasePrice;
    return FillCardUsage(
      capacity: capacity,
      usedOnDives: usedOnDives,
      otherUsed: card.otherFillsUsed,
      pricePerFill: price == null || capacity == null ? null : price / capacity,
      currency: card.purchaseCurrency,
    );
  }

  /// The fills the card was sold with, or null when the diver has not said.
  final int? capacity;
  final int usedOnDives;

  /// Fills used that are on no logged dive.
  final int otherUsed;

  /// The card's price shared over its capacity, in [currency]; null when
  /// either is unknown.
  final double? pricePerFill;
  final String currency;

  /// This usage with another count of fills on dives.
  FillCardUsage withUsedOnDives(int usedOnDives) => FillCardUsage(
    capacity: capacity,
    usedOnDives: usedOnDives,
    otherUsed: otherUsed,
    pricePerFill: pricePerFill,
    currency: currency,
  );

  int get used => usedOnDives + otherUsed;

  /// The fills left, below zero for a card gone over; null when the card
  /// has no capacity to count from.
  int? get left => switch (capacity) {
    final capacity? => capacity - used,
    null => null,
  };

  bool get usedUp => switch (left) {
    final left? => left <= 0,
    null => false,
  };

  /// The fills used past the capacity.
  int get over => math.max(0, -(left ?? 0));

  @override
  List<Object?> get props => [
    capacity,
    usedOnDives,
    otherUsed,
    pricePerFill,
    currency,
  ];
}

/// How many days before it expires a fill card starts saying so, and when
/// its first reminder comes.
const int kFillCardExpiryNoticeDays = 30;

/// Whether [card] is one the diver still holds: in the kit and not lost.
/// Whether it has a fill left is [FillCardUsage.usedUp].
bool isFillCardInUse(EquipmentItem card) =>
    card.isFitted && card.status != EquipmentStatus.lost;

/// The whole calendar days from [today] to [day], below zero once it has
/// passed. Each side is read by its own calendar date, so neither a clock
/// change between them nor the time of day moves the count, and a dive's
/// wall clock held as UTC compares with a local day.
int daysUntil(DateTime day, DateTime today) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
