# A Solo companion makes a solo dive (#5978)

## Problem

The Solo vs Buddy Dives card (Insights > Social) counted a dive as a buddy
dive as soon as a linked person was on it, unless that person was an Other
Diver (#5361). Some divers log their solo dives with a companion entry that
carries the Solo role, a marker that says nobody dived together. Those dives
all landed under Buddy, so the card showed no solo dives at all.

## Rule

A dive counts as solo when nobody on it is a real buddy and someone on it
is recorded as Solo: the diver's own role, or, when the diver holds no role
of their own, a companion whose role is Solo.

| Case | Result |
|---|---|
| Own role Solo, no companion | Solo (unchanged) |
| Companion with the Solo role, own role empty | Solo (was Buddy) |
| Own role Solo and a companion with the Solo role | Solo (was Buddy) |
| Several companions, all with the Solo role | Solo (was Buddy) |
| A Solo companion and an Other Diver | Solo (was Buddy) |
| A Solo companion, own role other than Solo (Instructor, ...) | Not recorded (was Buddy) |
| A Solo companion and a free-text buddy naming only them (an import writes both) | Solo (was Buddy) |
| A Solo companion or an Other Diver, and a free-text buddy naming someone else | Buddy (unchanged) |
| At least one companion with another role | Buddy (unchanged) |
| A free-text buddy naming someone, nobody linked | Buddy (unchanged) |
| No companion, no own role | Not recorded (unchanged, #1998) |

## Implementation

`soloVsBuddyColumnsSql` in `lib/features/dive_roles/data/buddy_link_counts_sql.dart`
is the one spelling of the four columns the rule reads (`has_linked`,
`buddy_text`, `linked_names`, `is_solo`). The card's count (`getSoloVsBuddyCount`), its
drill-in (`getSoloVsBuddyDiveIds`) and the Dive Focus factor
(`getFocusFactorRows`) all select it, so number, list and factor cannot
drift apart. `_focusBuddyKey` turns the columns into the answer; it asks
`LegacyNameParser.namesSomeoneBeside` whether the text names anyone who is
not linked.

`DiveMirrorService` gives a companion's profile its own copy of a dive and
swaps the two people's roles. With only the two of them on the dive, both
copies are buddy dives when the companion was a buddy, and both are solo when
the companion is Solo and the owner holds no role of their own, or Solo. They
differ where the two divers' answers do: beside a Solo companion, an owner
whose own role is Buddy or Instructor has a dive that is not recorded
(decision 4), and one with a real buddy on it too has a buddy dive, while the
companion's copy is Solo, as the companion recorded. So:

- A target who was Solo on the source was not the owner's buddy. They keep
  Solo as their own role, and the owner is Solo on their copy, so each one's
  buddy rankings count the other. An own role of Buddy changes nothing here:
  a Buddy link would make the copy a buddy dive, against the companion's own
  Solo. Solo stands beside no other role, so an
  owner with a role such as Instructor keeps it as an Other Diver instead,
  whom the rankings leave out. Everyone else on the dive is an Other Diver,
  as on the copy of an Other Diver (#5361).
- The owner's own Solo is never their role on the copy of a real buddy: a
  recorded buddy wins over Solo on the source, so the owner is a plain Buddy
  there.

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
   Instructor). Chosen: the companion's Solo does not count, so the dive is
   not recorded, as it would be without the companion. Rejected: Solo, as a
   literal reading of the issue's "at least one person recorded as Solo"
   suggests. The requester's rule is "with no role of my own I am solo, with
   a role I hold that role": an own role is the diver's answer, and a
   companion's role does not override it. This is narrower than the issue
   text and is called out in the PR.
5. **No companion and no own role.** Chosen: still Not recorded. Rejected:
   reading it as Solo. That was the old behaviour #1998 removed, because a
   log without buddy data showed most dives as solo.
6. **Free-text buddy beside linked people.** Chosen: the text counts when it
   names someone who is not linked. Importers write the text beside the link
   they make, so the Solo companion's own name must not turn the dive back
   into a buddy dive; a name that belongs to nobody linked is still a
   recorded buddy. Adding a person on the Buddies card hides the text but
   leaves it stored, so the dive would otherwise lose its buddy the moment an
   Other Diver was added. Names match as the free-text conversion matches
   them (`legacyNameKey`), and a name that begins with the whole of the other
   ("Kai", "Kai Berg") is the same person. Each linked person accounts for
   one name, so a linked "Kai" is not both "Kai Berg" and "Kai Lund". A
   linked name with a separator in it ("Berg, Kai") also matches by its
   parts, but only exactly, so it does not cover "Kai Lund". Rejected:
   ignoring the text on any dive with a linked person, as the dive page does
   when it decides what to show. Known limit: a companion renamed to
   something unrelated after the import no longer matches the text, so the
   dive reads as a buddy dive, as it did before.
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
- *Two links for one person, beside a free text.* `linked_names` lists people,
  not links, so a Kai linked twice still accounts for one name in the text.
  Two different people who share a name are both listed.
- *Large logs.* Up to three correlated subqueries per dive where there was
  one: `has_linked` as before, plus `is_solo` (only when the diver has no
  own role) and `linked_names` (only on a dive with free text). Each is a
  seek on `idx_dive_buddies_dive_id`; the names add a primary-key lookup per
  linked person. The card's count reads `has_linked` once more than
  before, and SQLite repeats the seek for each read. On 15,000 synthetic
  dives, all with free text and one link, the count went from about 40 ms to
  about 95 ms on a desktop.

## Out of scope

- The dive detail page text "Solo dive or no buddies recorded".
- A data migration; existing entries take effect as they are.
