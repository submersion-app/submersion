import 'package:equatable/equatable.dart';

const Object _undefined = Object();

/// The longest a buddy group's name may be, wherever it is typed or written.
const int buddyGroupNameMaxLength = 100;

/// A named circle of buddies (issue #5814): a dive shop's staff, a club, a
/// trip crew. Always owned by one profile, [diverId]. [diveCenterId] makes
/// it that shop's people, whom the dive buddy picker lists first on a dive
/// at the shop. [memberIds] are the buddies in the group, in no set order.
class BuddyGroup extends Equatable {
  final String id;
  final String diverId;
  final String name;
  final String? diveCenterId;
  final String notes;
  final List<String> memberIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  BuddyGroup({
    required this.id,
    required this.diverId,
    required this.name,
    this.diveCenterId,
    this.notes = '',
    List<String> memberIds = const [],
    required this.createdAt,
    required this.updatedAt,
  }) : memberIds = List.unmodifiable(memberIds);

  /// Whether the group links a dive centre.
  bool get isShop => diveCenterId != null;

  BuddyGroup copyWith({
    String? id,
    String? diverId,
    String? name,
    Object? diveCenterId = _undefined,
    String? notes,
    List<String>? memberIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => BuddyGroup(
    id: id ?? this.id,
    diverId: diverId ?? this.diverId,
    name: name ?? this.name,
    diveCenterId: identical(diveCenterId, _undefined)
        ? this.diveCenterId
        : diveCenterId as String?,
    notes: notes ?? this.notes,
    memberIds: memberIds ?? this.memberIds,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    diveCenterId,
    notes,
    memberIds,
    createdAt,
    updatedAt,
  ];
}
