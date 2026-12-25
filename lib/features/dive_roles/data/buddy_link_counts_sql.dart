import 'package:submersion/features/dive_roles/data/diver_role_set_sql.dart';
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

/// Whether the `dive_buddies` row [alias] is a companion recorded as Solo
/// (issue #5978). Solo excludes every other role in `DiveRoleSet`, and
/// `resolve` reads a Solo scalar as the whole set, so the scalar column
/// alone decides. Binds no parameters.
///
/// Spec: docs/design/specs/2026-12-20-solo-companion-design.md
String buddyLinkIsSoloSql(String alias) =>
    "COALESCE($alias.role = '${DiveRole.soloId}', 0)";

/// Joins the names in the `linked_names` column of [soloVsBuddyColumnsSql]:
/// the unit separator, which no name contains.
const linkedNamesSeparator = '\x1f';

/// The columns the Solo vs Buddy card reads from the dive [dive] (a table
/// alias):
///
/// - `has_linked`: a linked person who was the diver's buddy. Neither an
///   Other Diver (#5361) nor a Solo companion (#5978) is one here, though
///   the buddy rankings, which read [buddyLinkCountsSql], still count a Solo
///   companion.
/// - `buddy_text`: the legacy free-text buddy, or null when it is blank.
/// - `linked_names`: the names of everyone linked, whatever their role,
///   joined by [linkedNamesSeparator]; null on a dive without a text or
///   without links. A person linked twice, as older data can hold, is listed
///   once; two people who share a name are both listed, because each accounts
///   for one name in the text. An import writes the text beside the link it
///   makes, so the name of a Solo companion in it is no buddy, while a name
///   nobody linked has is one (`LegacyNameParser.namesSomeoneBeside`).
/// - `is_solo`: the diver's own role is Solo, or the diver holds no role
///   and a companion's role is Solo. An own role other than Solo is the
///   diver's answer, so a Solo companion does not override it.
///
/// Binds no parameters.
String soloVsBuddyColumnsSql(String dive) =>
    '''
  EXISTS (SELECT 1 FROM dive_buddies sb
    WHERE sb.dive_id = $dive.id AND ${buddyLinkCountsSql('sb')}
      AND NOT ${buddyLinkIsSoloSql('sb')})
    AS has_linked,
  NULLIF(TRIM($dive.buddy), '') AS buddy_text,
  CASE WHEN NULLIF(TRIM($dive.buddy), '') IS NOT NULL THEN
    (SELECT GROUP_CONCAT(sn.name, char(31)) FROM buddies sn
      WHERE sn.id IN (SELECT st.buddy_id FROM dive_buddies st
        WHERE st.dive_id = $dive.id))
    END AS linked_names,
  (COALESCE($dive.diver_role = '${DiveRole.soloId}', 0)
    OR (${diverRoleUnsetSql('$dive.diver_role')}
      AND EXISTS (SELECT 1 FROM dive_buddies ss
        WHERE ss.dive_id = $dive.id AND ${buddyLinkIsSoloSql('ss')})))
    AS is_solo
''';
