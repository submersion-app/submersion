import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';

/// Whether the `dive_buddies` row [alias] counts as a buddy in the buddy
/// statistics (issue #5361): every link does, except one whose primary role
/// is Other Diver, someone who was on the dive without being the diver's
/// buddy. Other Diver ranks first in `DiveRoleSet`, so the primary role is
/// Other Diver whenever the person holds it and the scalar column alone
/// decides. Binds no parameters.
///
/// Spec: docs/design/specs/2026-12-04-other-diver-role-design.md
String buddyLinkCountsSql(String alias) =>
    "($alias.role IS NULL OR $alias.role <> '${DiveRole.otherDiverId}')";
