# Repair database, and a launch that checks only when needed

## Intent

Every launch runs the whole open-time pass over the database, although almost
every library is already healthy. The maintainer wants a Repair database option
that runs those routines on demand, so that launch can stop repeating them.

For a diver whose logbook looks wrong, or someone helping them. A healthy
library never needs the button: launch, imports and sync handle the usual cases.

## Today

`_beforeOpen` (`lib/core/database/migrations/before_open.dart` and its parts)
runs about 317 distinct steps on every open, in the main app, the headless
isolate and each pop-out window. Most only assert that a table, column or index
exists. They are there because two branches can claim one schema version: a
database that took the other branch's number skips that rung for good. About 30
steps also touch rows.

Measured on a Mac, on copies of one real library already at the current schema:

| | 42 dives | scaled to 14,994 dives |
| --- | --- | --- |
| Open, total | about 150 ms | about 200 ms |
| Statements | 1,063 | 1,063 |
| of which structure checks | 1,009, about 98 ms | 1,009, about 86 ms |
| of which everything else | 54, about 8 ms | 54, about 74 ms |

Comparing that library's whole structure with what the code expects took about
3 ms and found no difference in 2,519 columns and 202 indexes.

## Goals

- Launch runs the full pass only when it is needed.
- A Repair database page runs everything, on demand, and says what it changed.
- No library that heals itself today stops doing so.

## Non-goals

- Deleting routines. The full pass still needs them; retiring one is later work.
- Replacing the single schema number with named steps.
- Repairing a damaged database file. The page detects it and points to Backups.
- Repairing rows that name a missing parent. Sync does that already.

## Anti-goals

- A database that opens today must never fail to open because a check was
  skipped.
- The repair must not undo a choice the diver made.

## Approaches

Decided with the maintainer, in two steps.

What launch does once the button exists:

1. **Check only when needed (picked).** Safe, and removes nearly all the cost.
2. Add the button and leave launch alone. Nothing is retired.
3. Move the routines to the button only. A missing column could stop the app
   from opening, with no way to reach the button.

How launch decides:

1. **Compare the structure (picked).** Catches skipped rungs, restored files and
   branch switches. Cannot see foreign key rules, defaults or bad rows.
2. **Save a stamp (picked in part, for what 1 cannot see).** Alone, it reports
   "fine" when two development branches share a version.
3. Track every upgrade step by name. Fixes the root cause, but it is by far the
   largest and riskiest change.

## Design

### 1. Launch

`_beforeOpen` becomes a short decision, followed by the steps every open needs.

The **full pass** is today's body, in today's order. It runs when any of these
holds:

- the database was just created or upgraded;
- the structure differs from what the code expects;
- the stored stamp is missing or differs from this build's;
- repairs are marked as owed (section 3).

On every open, whether or not the pass ran:

- `PRAGMA foreign_keys = ON`, after the pass's table rebuilds as today;
- the built-in lists (dive types, dive roles, service kinds, currency rules,
  checklist templates, site types), about 5 ms;
- the change log step, last, as today, `recursive_triggers` included.

If the check itself throws, the full pass runs. If the structure still differs
after a full pass, the app opens as it does today, logs what differs, and saves
no stamp, so the next launch tries again. The worst case is today's cost.

### 2. What "expected" means

- **Tables and columns** come from drift's own definitions: name, type, NOT NULL
  and primary key.
- **What drift does not declare** (raw SQL indexes, `dive_profile_series_history`)
  comes from a checked-in list. A test compares the list with a freshly created
  database and prints the lines to add.
- **Leftovers** that must be gone come from a second short list: retired columns
  and tables that the pass drops today, `backup_info` among them.
- Any other extra table or column is ignored, since a parallel branch may have
  added it.

The live side is read with one joined query over `sqlite_master` and
`pragma_table_info`, plus one for indexes.

The **stamp** is a hash of the schema version, `BUILD_DATE`, the expected
structure, and a revision constant to raise when a routine changes without
changing the structure. `BUILD_DATE` is already set on every shipped release
build, so each app update gets one full pass. A local build has none, and
relies on the other three.

The stamp lives in the database, in a small table that never syncs, so it
travels with the file: a restored backup from an older build carries an older
stamp and gets a full pass. The table takes the next free schema version, with
its own rung and backstop.

### 3. Data repairs

The repairs of dive sources, computer links, serial numbers, connections and
device gear leave the every-launch path. They run:

- in every full pass;
- after a file import, a dive computer download, and a sync or library
  adoption, once per run and in the background, when the rows are in place;
- from the button.

Some code counts on "the next open" to finish its work, the UDDF importer for
one. To keep that promise, a run that may need repairs marks them as **owed**
before it writes, and the mark is cleared only when the repairs succeed. If they
fail, or the app is killed part way, the next launch sees the mark and runs the
full pass. Comments that promise the next open are corrected.

### 4. The button

Settings > Data > Data tools > Repair database, on a page of its own.

```text
 <  Repair database
 ------------------------------------------------
 Checks your dive log and fixes problems left by
 older versions, imports or sync. Your dives,
 notes and photos are not deleted.

 A backup is made first.

              [ Check and repair ]
 ------------------------------------------------
 [ok] Backup saved          today, 14:52
 [ok] Database file         no damage found
 [ok] Tables and indexes    2 were missing, added
 [ok] Dive details          14 dives corrected
 [ok] Dive computers        1 computer linked
```

In order:

1. **Backup**, through `BackupService.performBackup`, with a note that names the
   repair. If it fails, nothing else runs and nothing is changed.
2. **Database file:** `PRAGMA quick_check`. On damage, stop, say so, and offer
   the Backups page.
3. **Tables and indexes:** the structure comparison, then the full pass, then
   the comparison again. The row counts what was missing and is now there.
4. **Dive details:** the repairs `SyncService._repairLegacyPeerRows` runs after
   a sync, over the whole library.
5. **Dive computers:** the data repairs of section 3.

A step that fails is marked as failed and the later ones still run. If nothing
needed fixing, the page says "No problems found." Results stay until the page is
left.

**Left out on purpose**, because rerunning them would undo the diver's choices:

- `ComputerGearDiveHeal`, which would put a computer back on dives it was
  removed from;
- `clearTransmitterLabelTankNames`, which could clear a cylinder name the diver
  chose.

**While it runs:**

- Steps 3 to 5 hold the database with drift's `exclusively`, so no other write
  lands between them. Foreign keys are off only around the pass, because one of
  its rebuilds needs that, and are always switched back on.
- The page cannot be left, and shows which step is running.
- The change log records none of the corrections, as for the same repairs after a
  sync.
- Afterwards every open screen refreshes.

**When it is not offered:** the button is disabled during a sync, with a line
saying why, and the row is disabled in demo mode.

### 5. Shared code

The after-sync repairs move out of `SyncService` into one function that sync and
the button both call, so a repair added later reaches both. Each reports how many
rows it changed. The data repairs of section 3 get the same treatment.

## Testing

- Expected structure: a fresh database matches; the raw SQL list is complete.
- Comparison: a missing table, column or index, a wrong type or NOT NULL, and
  each leftover are reported; an unknown extra is not.
- Launch: a healthy, stamped database skips the pass, proved by counting
  statements. Each trigger in section 1 runs it, and a second open then skips.
- Healing: for a sample of tables, columns and indexes from old and new rungs,
  drop one from a stamped database, reopen, and it is back.
- Upgraded databases: the existing migration fixtures end with no difference, so
  an old library does not run the full pass forever.
- Owed repairs: a killed or failed run leaves the mark, and the next open clears
  it.
- Button: backup failure and file damage each stop it; one failing step does not
  stop the rest; a second run finds nothing; the two excluded fixes do not run;
  foreign keys are back on after a failure.
- The page on phone and desktop widths, light and dark, with no problems, many
  corrections and a failure.
- The open timed again on the same copies, before and after.

Existing tests that reopen a database and expect a data repair will need to clear
the stamp first.

## Left to the builder

File layout, names, final wording within the sense above, translations, icon, how
the page draws progress, and how the end of an import, download or sync is
hooked.
