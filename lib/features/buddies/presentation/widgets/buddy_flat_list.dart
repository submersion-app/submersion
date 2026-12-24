import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_heading.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

/// The Buddies list when it is not grouped (issue #6081): the [favorites]
/// under a heading, then the [others] under theirs. With no favourites there
/// is nothing to tell apart, so the list has no headings.
///
/// A heading is part of the first row under it, so a keyboard move to that
/// row brings the heading into view too, and a row's index is its buddy's
/// place in the two lists.
class BuddyFlatList extends StatelessWidget {
  const BuddyFlatList({
    super.key,
    required this.favorites,
    required this.others,
    required this.tileBuilder,
    required this.currentBuddyId,
    required this.onMove,
    required this.onActivate,
    required this.onRefresh,
    this.controller,
  });

  final List<BuddyWithDiveCount> favorites;
  final List<BuddyWithDiveCount> others;
  final Widget Function(BuildContext context, BuddyWithDiveCount entry)
  tileBuilder;
  final String? currentBuddyId;
  final ValueChanged<String> onMove;
  final ValueChanged<String> onActivate;
  final Future<void> Function() onRefresh;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final buddies = [...favorites, ...others];
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: KeyboardListNavigator(
        keys: [for (final b in buddies) b.buddy.id],
        currentKey: currentBuddyId,
        onMove: onMove,
        onActivate: onActivate,
        child: ListView.builder(
          controller: controller,
          // A few buddies fit the screen, and could not be pulled to refresh.
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 80),
          itemCount: buddies.length,
          itemBuilder: (context, index) => KeyboardListItem(
            navigationKey: buddies[index].buddy.id,
            header: _headingAbove(context, index),
            child: tileBuilder(context, buddies[index]),
          ),
        ),
      ),
    );
  }

  /// The heading above the row at [index], or null for a row that opens
  /// neither part.
  Widget? _headingAbove(BuildContext context, int index) {
    if (favorites.isEmpty) return null;
    if (index == 0) {
      return BuddyListHeading(context.l10n.diveLog_filterChip_favorites);
    }
    if (index == favorites.length) {
      return BuddyListHeading(context.l10n.buddies_picker_allBuddies);
    }
    return null;
  }
}
