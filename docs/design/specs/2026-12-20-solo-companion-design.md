# A Solo companion makes a solo dive (#5978)

## Problem

The Solo vs Buddy Dives card (Insights > Social) counted a dive as a buddy
dive as soon as a linked person was on it, unless that person was an Other
Diver (#5361). Some divers log their solo dives with a companion entry that
carries the Solo role, a marker that says nobody dived together. Those dives
all landed under Buddy, so the card showed no solo dives at all.

## Rule

A dive counts as solo when nobody on it is a real buddy and at least one
person on it is recorded as Solo: the diver's own role, or a companion whose
role is Solo.

| Case | Result |
|---|---|
| Own role Solo, no companion | Solo (unchanged) |
| Companion with the Solo role, own role empty | Solo (was Buddy) |
| Own role Solo and a companion with the Solo role | Solo (was Buddy) |
| Several companions, all with the Solo role | Solo (was Buddy) |
| A Solo companion and an Other Diver | Solo (was Buddy) |
| At least one companion with another role | Buddy (unchanged) |
| A free-text buddy naming someone | Buddy (unchanged) |
| No companion, no own role | Not recorded (unchanged, #1998) |

## Implementation

`soloVsBuddyColumnsSql` in `lib/features/dive_roles/data/buddy_link_counts_sql.dart`
is the one spelling of the three columns the rule reads (`has_linked`,
`buddy_text`, `is_solo`). The card's count (`getSoloVsBuddyCount`), its
drill-in (`getSoloVsBuddyDiveIds`) and the Dive Focus factor
(`getFocusFactorRows`) all select it, so number, list and factor cannot
drift apart. `_focusBuddyKey` is unchanged; only its inputs moved.

## Decisions

1. **How a Solo companion is detected.** Chosen: the scalar
   `dive_buddies.role = 'solo'`. Rejected: reading `dive_buddy_roles`.
   Solo excludes every other role (`DiveRoleSet.normalize`), and `resolve`
   reads a Solo scalar as the whole set, whatever the junction holds, so the
   scalar alone decides, as it already does for Other Diver.
2. **Buddy rankings.** Chosen: unchanged. Top Dive Buddies, the regular-buddy
   observations and the Buddies overview keep counting a Solo companion
   (`buddyLinkCountsSql` is untouched). Rejected: dropping Solo companions
   there as well. The diver entered the companion on purpose and wants it
   counted; only the solo/buddy split changes.
3. **My role card.** Chosen: unchanged. It shows the diver's own role, and a
   companion's role is not the diver's.
4. **Own role other than Solo beside a Solo companion** (for example
   Instructor). Chosen: Solo, as the rule says "at least one person recorded
   as Solo". Rejected: requiring the own role to be empty or Solo. The own
   role describes the diver's job, not whether anyone dived with them, and a
   second rule would make the table harder to explain.
5. **No companion and no own role.** Chosen: still Not recorded. Rejected:
   reading it as Solo. That was the old behaviour #1998 removed, because a
   log without buddy data showed most dives as solo.
6. **Free-text buddy naming someone beside a Solo companion.** Chosen: Buddy.
   The text names a person the diver dived with; the Solo marker on another
   entry does not cancel that.
7. **Parameter binding.** Chosen: the Solo id is written into the SQL as a
   constant, like `buddyLinkCountsSql` writes Other Diver. Rejected: keeping
   it as a bound parameter, which made every caller put it first in its
   parameter list and was easy to get out of order.

## Stress test

- *A companion holds Solo beside another role.* Cannot be stored as such:
  normalize drops Solo beside any other role, so the scalar is that other
  role and the companion is a buddy.
- *A legacy row with a null role.* Counts as a buddy, as before; the
  `COALESCE` keeps a null role from turning the `NOT` into null.
- *Two links for one person, Solo and Buddy (legacy duplicates).* The Buddy
  link makes it a buddy dive, the safe reading.
- *Large logs.* Two correlated `EXISTS` on the `dive_buddies.dive_id` index,
  one more than before; the card already ran one per dive.

## Out of scope

- The dive detail page text "Solo dive or no buddies recorded".
- A data migration; existing entries take effect as they are.
