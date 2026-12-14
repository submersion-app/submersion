import 'package:flutter/material.dart';

/// A buddy page card's heading, with an optional [action] such as a
/// "View All" link at its trailing edge.
///
/// A full-width wrap, not a row: when a narrow phone or a large text size
/// leaves no room beside the heading, the action drops under it instead of
/// running off the card, and a heading too long for one line wraps.
class BuddySectionHeader extends StatelessWidget {
  final String title;
  final Widget? action;

  const BuddySectionHeader({super.key, required this.title, this.action});

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          ?action,
        ],
      ),
    );
  }
}
