# Match a second computer's dive by its depth profile

Date: 2027-01-01. Issue: #6392.

## Intent

A diver wears two computers. The second one's clock is wrong, by a missed
daylight saving change or by months of drift. Its dives match nothing within
the few minutes the time based checks allow, so they end up in the log twice.
The depth profiles show that they are the same dives.

## Goals

1. A download that matches nothing by time is compared by depth profile with
   the dives up to 2 hours away. A clear match is suggested as another
   computer, with the clock difference.
2. The data quality check finds the same pairs among dives already logged.
3. Many such pairs can be merged at once, after an overview.
4. The logged dive keeps its date and time.

## Non-goals

- Setting a dive computer's clock.
- Correcting the time of a logged dive.
- Assigning several short recordings to one long dive.

## Design

### The matcher

`DiveProfileMatcher` is pure. It resamples both traces to a 10 second grid and
tries every shift up to 20 minutes, because one computer may start recording
at the shore and the other in the water. Two recordings are one dive when, at
the best shift:

- the root mean square depth difference is at most 0.4 m plus 0.4% of the
  maximum depth, after a constant ratio of up to 4% between the sensors
  (fresh against salt water) is taken out;
- it is also at most a quarter of the standard deviation of the depth, since
  on a flat pool dive any two dives lie close together. Only the time under
  water counts for that, or a few minutes at the surface would give a flat dive
  a shape;
- what only one of the two recorded stays shallower than 3 m. Anything deeper
  is a piece of the dive the other lacks.

Recordings with under 10 minutes below 1.5 m are never compared.

Of several candidates the best one counts only when the next has at least 1.5
times its error and 0.25 m more. Otherwise none is chosen.

### The search

`DiveProfileMatchFinder` reads the candidates within 2 hours, drops those whose
stored maximum depth is too far off, and only then reads profiles. Both callers
use it:

- The dive computer adapter, for downloads that no time based check matched
  and before drafts and plans are filled. A logged dive that another download
  stands for is taken, unless that download was matched by time alone and its
  own profile contradicts the dive. Such a download is searched by profile too,
  and gives the dive up when the profile of another download fits it. Two
  downloads that fit one dive equally well get none.
- The quality context builder, for logged dives. Only a pair that choose each
  other counts, so the result does not depend on the scan order. Both dives
  have to name their computer.

A dive of the same computer is never a candidate. Any shared computer or
serial counts as the same, and so does an equal model where a serial is
missing, also when the computer was registered twice. Profiles that
agree within 3 cm as recorded are one recording stored twice. The ratio between
the sensors stays in for that check: without it, two computers that differ by
the ratio alone would look like a copy.

### What the diver sees

- The import review shows "Same depth profile as a logged dive. Clock is 1h 8m
  behind." Nothing is preselected. **Consolidate matched** covers many.
- The **Likely duplicate** check names the clock difference.
- The **Duplicates** chip of the inbox has a button that lists all such pairs
  with a checkbox each, merges the ticked ones and offers one Undo. Each pair
  is searched again first, because the dives may have changed since the scan.
  It is searched once more when the diver confirms: if a ticked pair changed,
  for example through a sync, nothing is merged and the updated list asks
  again. Right before its own merge each pair is checked a last time, and one
  that changed during the run counts as failed.
  Pairs that no longer match are scanned again, so no finding stays behind
  that nothing can act on. **Consolidate** on a single such card opens the
  combine dialog, as for a pair found by time.
  The dive logged first stays, unless the diver swaps the two.

## Decisions

| Question | Chosen | Rejected, and why |
| --- | --- | --- |
| Is `ProfileAlignmentResult.isStrongMatch` strict enough? | A matcher of its own | It allows 5% of the depth, 5 m on a 100 m dive. It places a recording the diver already assigned, so it need not be stricter |
| Is 2 hours enough? | Yes | A wider window also covers a wrong time zone, but brings in more dives of the day and of the days around it |
| Consolidate without asking on a very good match? | No | The profile is the only evidence, and the issue asks for a suggestion |
| Two dives by the same model, serial unknown | Same computer | Merging a re-import as a second computer is worse than missing a pair the diver can still merge by hand |
| A logged pair where a dive names no computer? | No pair | It may be one recording imported twice, for the same reason as above. A download is still suggested such a dive, since the diver confirms each one |
| A match by time whose profile contradicts the dive? | It stays until another profile fits better | With a clock one dive off, each download starts when another dive did. Without a better fit the profile alone is no reason to drop the match |
| Which dive stays in a merge? | The one logged first, with a button to swap | It usually holds the diver's entries, and its time is the one the diver has lived with. After downloading the backup computer first, the other one is right |
| One change log entry for the whole bulk merge? | One per pair | Each can then be reverted alone; the Undo in the message covers all |
| Where does a merged recording go on the timeline? | Where the matcher found it | Searching again with `ProfileAligner` trusts a clock up to 5 minutes off and looks no further than 15 minutes |
| Offer Replace source for a profile match? | No | The logged dive holds no source of this computer, so there is nothing to replace |
| Silence the whole-hour clock check for a merged source? | No | The clock is wrong, and the first repair offered corrects only that source's times. Silencing it would also hide sources merged by hand |

## Checks

The limits were set on a private log with more than a hundred pairs confirmed
by hand. All pairs that are one dive on two computers were found. The very
short recordings and the recordings that are only a part of a longer, combined
dive were not. Comparing every dive with every other dive of similar depth,
whatever its date, gave no false match. Merging all pairs and undoing it
restored the log.
