import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// The Buddies overflow menu's value for "Manage groups" (issue #5814).
const String manageBuddyGroupsMenuValue = 'manage_groups';

/// Where buddy groups are managed.
const String buddyGroupsLocation = '/buddies/groups';

/// The Buddies overflow menu's "Manage groups" entry.
PopupMenuItem<String> manageBuddyGroupsMenuItem(BuildContext context) =>
    PopupMenuItem(
      value: manageBuddyGroupsMenuValue,
      child: ListTile(
        leading: const Icon(Icons.groups_outlined),
        title: Text(context.l10n.buddies_groups_manage),
      ),
    );

/// Opens the Manage groups page.
void openBuddyGroups(BuildContext context) => context.push(buddyGroupsLocation);
