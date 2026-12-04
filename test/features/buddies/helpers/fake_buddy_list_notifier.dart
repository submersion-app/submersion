import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';

/// Records every call made on the buddy list instead of reaching the real
/// repository, which widget tests have no database for, so a test can show
/// what a tap wrote, or that it wrote nothing. Every call is a no-op,
/// mirroring the `noSuchMethod`-based mocks elsewhere in this feature.
class FakeBuddyListNotifier extends StateNotifier<AsyncValue<List<Buddy>>>
    implements BuddyListNotifier {
  FakeBuddyListNotifier() : super(const AsyncValue.data(<Buddy>[]));

  /// The names of the methods called, in order.
  final List<Symbol> calls = [];

  /// The favourites set, as (buddy id, favourite) pairs, in order.
  final List<(String, bool)> favoriteWrites = [];

  /// Thrown by [setFavorite] when set, standing in for a failed write.
  Object? favoriteError;

  @override
  Future<void> setFavorite(String buddyId, bool isFavorite) async {
    calls.add(#setFavorite);
    favoriteWrites.add((buddyId, isFavorite));
    final error = favoriteError;
    if (error != null) throw error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) calls.add(invocation.memberName);
    return null;
  }
}
