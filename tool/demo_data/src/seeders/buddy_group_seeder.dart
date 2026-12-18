import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

import '../story/story_plan.dart';
import 'seed_context.dart';

/// Buddy groups and buddy tags (issue #5814): the guides and instructors
/// as the first dive centre's staff, the regular buddies as a club, and
/// buddies tagged by what they do. Runs after the divers and places
/// seeders, whose buddies, centres and tags it links.
class BuddyGroupSeeder implements DemoSeeder {
  @override
  String get name => 'buddy groups and buddy tags';

  @override
  Future<void> seed(DemoSeedContext ctx) async {
    final people = ctx.plan.people;
    if (people.isEmpty) return;
    final at = ctx.anchor;
    List<String> ids(bool Function(FictionalPerson p) keep) => [
      for (final p in people)
        if (keep(p)) ctx.buddyId(p.id),
    ];
    final staff = ids(
      (p) => p.role == PersonRole.guide || p.role == PersonRole.instructor,
    );
    final club = ids(
      (p) => p.role == PersonRole.regular || p.role == PersonRole.techTeam,
    );
    final everyone = ids((_) => true);

    final groups = BuddyGroupRepository();
    final center = ctx.plan.centers.firstOrNull;
    await groups.createGroup(
      BuddyGroup(
        id: 'demo-group-staff',
        diverId: DemoSeedContext.diverId,
        name: center == null ? 'Dive shop staff' : '${center.name} staff',
        diveCenterId: center == null ? null : ctx.centerId(center.id),
        memberIds: staff.isEmpty ? everyone.take(2).toList() : staff,
        createdAt: at,
        updatedAt: at,
      ),
    );
    await groups.createGroup(
      BuddyGroup(
        id: 'demo-group-club',
        diverId: DemoSeedContext.diverId,
        name: 'Home dive club',
        notes: 'Thursday evening shore dives.',
        memberIds: club.isEmpty ? everyone.skip(2).toList() : club,
        createdAt: at,
        updatedAt: at,
      ),
    );

    final links = TagLinkRepository(TagScope.buddies);
    final instructorTag = ctx.tags['Instructor'];
    final photoTag = ctx.tags['Photographer'];
    final instructors = ids((p) => p.role == PersonRole.instructor);
    if (instructorTag != null) {
      await links.addTags(
        instructors.isEmpty ? everyone.take(1).toList() : instructors,
        [instructorTag],
        notify: false,
      );
    }
    if (photoTag != null) {
      await links.addTags(
        [club.isEmpty ? everyone.last : club.first],
        [photoTag],
        notify: false,
      );
    }
  }
}
