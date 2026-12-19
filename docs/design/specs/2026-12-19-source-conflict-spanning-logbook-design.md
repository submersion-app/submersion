# Conflicting sources: a logbook that spans the primary recording

Date: 2026-12-19. Issue: #5925. Follows #5610 and PR #5629.

## Problem

A dive logged in segments often carries three sources:

- a short pre-dip, stored as a source of its own,
- the main dive, downloaded from the computer and marked primary,
- a logbook source (for example an older UDDF import) whose runtime runs from
  the pre-dip to the end of the main dive, pause included.

All three are correct: the logbook's runtime is the sum of the segments and
the pause. `SourceConflictDetector` (v3) still raises a duration info on the
logbook, because `_windowWithin` only recognises a source that lies *inside*
the primary's window. A source that *spans* the primary gets no window and
falls through to the plain duration comparison. A logbook without a trace of
its own, and without the `dive_computer` format, deliberately gets no window
at all (#4574), with the same result.

Reproduced with made-up values (seconds from the logbook's entry): logbook
0-5500 s, pre-dip 30-400 s, main dive 1000-5480 s as primary. The detector
reports `{primarySeconds: 4480, sourceSeconds: 5500}` on the logbook, with and
without a logbook trace of its own.

## Behaviour

The duration comparison for a source `s` against the primary `p` is skipped
when both of these hold:

1. **`s` spans `p`.** `s` starts no later than `p` and ends no earlier than
   `p`, each within `sourceWindowSlackSeconds` (120 s).
2. **`s`'s extra length is accounted for by other sources of the dive.** For
   each end where `s` runs past `p` by more than the slack:
   - *before*: another source starts within the slack of `s`'s start and lies
     in the part before `p` (it ends no later than `p`'s start plus the slack);
   - *after*: another source ends within the slack of `s`'s end and lies in
     the part after `p` (it starts no earlier than `p`'s end minus the slack).

   An end that does not run past `p` by more than the slack needs nothing.

Everything is read from entry and exit times (exit time, else entry plus the
source's length), so a logbook without a trace of its own is covered too.
Depth and temperature are compared as before: a logbook that spans the whole
dive should report the dive's maximum depth.

The detector version goes from 3 to 4, so the findings v3 raised are
re-evaluated on the next scan.

## Unchanged

- `a longer recording is still compared on duration`: the longer source starts
  with the primary and no other source explains its extra length, so the
  finding stays.
- `a source without its own samples is still compared on duration` (#4574).
- Duration and depth findings on the pre-dip source itself (see Out of scope).

## Decisions

1. **Does a spanning logbook count as no conflict without other sources, when
   the dive's runtime equals the logbook's?** No. The dive's runtime is often
   copied from that very logbook when it was imported first, so the equality
   proves nothing and would make the check circular. Without a recording that
   accounts for the extra time, a logbook longer than the computer's download
   is exactly what the duration check is for (a wrongly entered runtime, a
   second dive merged in). Rejected: exempting on runtime equality.
2. **What "accounted for" means.** The logbook's outer bounds must coincide
   with another source's bounds (start with start, end with end), and that
   source must lie in the extra part. Rejected: "any source lies somewhere in
   the extra part", which would also excuse a logbook that starts long before
   the pre-dip, i.e. an extra length nothing explains. The pause between the
   pre-dip and the main dive needs no source: it is the part the logbook
   counts and no computer records.
3. **Which sources may explain.** All sources of the dive except `s` and the
   primary, including fragments under a minute and copies the comparison
   leaves out: a 40 s pre-dip is still a recording of where the logbook
   starts. A copy of `s` itself cannot explain it, since it does not lie in
   the extra part.
4. **Times, not placed traces.** The check compares sources with each other
   by their recorded times. A trace placed on the primary's timeline exists
   only for some sources, and mixing the two time bases would make the
   comparison inconsistent. A clock that is far off (a time zone mix-up)
   simply fails the check, and the finding stays: the conservative outcome.
5. **Missing times.** A source, primary or candidate without an entry time,
   or without a length to derive its end from, takes no part: the duration is
   compared as before.
6. **Severity and scope.** The finding is an info and the pattern is rare;
   the change touches only the duration branch, so no other finding changes.

## Stress test

- *Logbook clock off by a few minutes*: within the 120 s slack it still
  passes; beyond it the finding stays, which is the existing behaviour for
  clock drift in this detector.
- *Logbook runs past the primary at the end only* (a post-dip recorded
  separately): the after-side rule covers it symmetrically.
- *Several pre-dips*: the first one anchors the logbook's start; the others
  are in the pause, which needs no source.
- *A second computer worn for the whole session that starts with the
  logbook*: it does not lie in the part before the primary, so it does not
  explain the logbook's extra length; it is compared against the primary on
  its own merits as before.
- *Primary is only the longest source (no source marked primary)*: a source
  that spans it would be longer, so it would itself be the reference; the case
  does not arise.
- *Duplicate findings*: findings are keyed by discriminator; skipping the
  duration branch removes `duration:<logbook>`, and the version bump retires
  the old one.

## Out of scope

- A pre-dip source lying before the primary is still compared on its own
  duration and depth against the primary. For a file source without a trace
  this is deliberate (#4574); a pre-dip with a trace of its own that lies
  outside the primary's window would need a window relative to the spanning
  logbook, a separate change if it shows up in practice.
