# Species pack runbooks and process

Date: 2026-12-31. Issue #6351, and submersion-app/species-pack#15.

## Intent

Rebuilding, retraining, measuring and publishing the species pack should
not depend on one session's memory. Before this change the procedure was
spread over a 1,183-line guide in this repository, one-off plans per run,
and hand-kept logs in loose folders. A run paused for a week, a script
added on a branch, or a pack republished under the same version each left
knowledge that only the session doing it held.

## Goals

- One place that says which procedure a given change needs.
- A page per kind of work, beside the scripts it describes.
- A convention for long runs, so a paused run can be resumed by someone
  who did not start it.
- A release checklist that records what was checked and the maintainer's
  yes.
- A check in CI that keeps the pages from falling behind the scripts.

## Non-goals

- Changing the pipeline, a bar or a published pack.
- A tool that drives a rebuild end to end. The steps have judgement in
  them (labelling by eye, a gate that can fail, the maintainer's choices),
  and the runs last days.
- Documenting the tower fine-tune. Its scripts are on an unmerged branch
  and its gate has not run; see "Work in flight".

## Anti-goals

- Pages that restate a script's options and then drift from them.
- A second copy of the app's manifest contract in the pack repository.
- Anything that publishes, or makes publishing easier to do unasked.

## Approaches

1. **The GitHub wiki.** Rejected for runbooks. This repository's wiki
   holds diver-facing how-to pages and the benchmark write-up. A wiki page
   is not reviewed, not versioned with the scripts, not checked by CI, and
   not present in a checkout, where the work happens. One reader-facing
   page (how the model is built and measured) would fit there beside the
   benchmark page; it is a separate, public piece of writing and is not
   part of this change.
2. **Split the guide inside this repository.** One repository and one
   pull request, and no links across repositories. Rejected: the commands
   run in species-pack, so every pipeline change would need a second pull
   request here, which is how the pages fell behind. Nothing here could
   check them against the scripts.
3. **Runbooks in species-pack, beside the scripts (chosen).** A script and
   its page change in one pull request, and a test there can hold them
   together. The cost is links across two repositories and two pull
   requests for this change.

## The design

### In species-pack

- `docs/README.md`: what a pack holds, the kinds of work, a table from
  "what changed" to "what to run and how to publish it", the rules that
  always hold, and an index of every script.
- `docs/build.md`, `measure.md`, `train-naming.md`, `divers.md`,
  `publish.md`: one procedure each. The build, measure, train and publish
  text moved from this repository's guide; the ONNX engine gate, the diver
  detector's rebuild and the same-version republishes are written down for
  the first time.
- `docs/runs.md`: the work folder, `env.sh`, the run log (`progress.md`),
  pausing and resuming, picking up another's run, and what happens when a
  run ends. It writes down what the November and December runs did by
  habit.
- `docs_test.py`: fails when a script is not in the index, when a page
  names a script that is gone, or when a link between pages is broken. It
  runs with the other tests in CI.
- `.github/ISSUE_TEMPLATE/pack-release.md`: the release checklist as an
  issue, one per release or republish.
- `CLAUDE.md`: the standing rules for anyone working there with an agent:
  never publish unasked, long runs keep a log, start a republish from the
  published manifest, a failed gate is a finding.

### In this repository

`docs/developer/species-identification.md` keeps the app's side: where the
feature is on, the engines, the manifest the app accepts, what a device
does with each part of a pack, and the in-app behaviour of levels, names
and divers. Its build, publish, measure and train sections become short
pointers, under the same headings so existing links hold, plus a table of
which changes here need work in the pack repository.

## Work in flight

- **The naming quality run** (a fine-tuned image tower) is paused part-way
  through its check run. Its scripts are 19 unpushed commits on a
  species-pack branch that is behind main. This change does not touch that
  branch or its work folder. When the branch merges main, `docs_test.py`
  fails until its new scripts are in the index: that is the prompt to add
  `docs/fine-tune.md` in the same pull request, written by the run that
  knows the procedure. Its plan's last step ("the developer guide's
  species identification section updated") now means that page.
- **Its base pack predates the diver detector.** The run's base folder was
  assembled on 2026-12-13; the diver detector was published into
  `2026.11.20.0513` on 2026-12-23. A trained pack copies what its base
  folder holds, so a pack derived from that folder would have no diver
  model. `divers.md`, `train-naming.md` and the release checklist now ask
  for this check.
- **The cloud benchmark** stays documented in the pack repository's
  README; the index points there.

## Calls made without asking

The maintainer handed the design calls over. These are the ones worth a
second look:

- Runbooks moved out of this repository's guide, not copied.
- A `CLAUDE.md` in species-pack, which had none.
- "Long runs start on the maintainer's yes" as a written rule, with the
  threshold at about an hour, iNaturalist fetches at scale, and any paid
  call.
- A release issue per pack release or republish.
- The venv is `.venv` on every page (the README's name); the guide here
  used `.venv-species-pack`.

## Order of merging

Two pull requests: species-pack first (its issue #15), then this
repository (issue #6351), since the guide's links lead to pages that exist
only once the first is merged.

## Follow-ups

- `docs/fine-tune.md` in species-pack, with the naming quality work.
- The reader-facing wiki page, if wanted.
