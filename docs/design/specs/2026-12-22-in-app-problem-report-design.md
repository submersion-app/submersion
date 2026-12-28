# In-app problem reports, phase 1: relay and text form

Issue: #5979 (this phase does not close it). Related: #2620, #2685.

"Decided" marks the maintainer's choices. "Call" marks a choice made while
writing this document, open to correction.

## Intent

Divers without a GitHub account report bugs on forums, because "Report an
issue" only opens GitHub. Let anyone send a bug or a change request from inside
the app, see exactly what becomes public, and check later whether it is open or
closed.

## Goals

- A report reaches `submersion-app/submersion` as an issue with no GitHub account.
- Nothing typed is lost before it is sent, including across a restart.
- The app contains no credential.
- Works on every platform the app ships on, including the web build.

## Non-goals (later phases of #5979)

Screenshots and the floating button, debug logs, dive data, encrypted
attachments, email, answering maintainer questions from the app.

## Anti-goals

- Publishing anything the preview did not show.
- Sending anything typed before the diver agrees.
- Two issues from one report because a reply was lost.
- A form that is offered but cannot send.

## Approaches

1. **Cloudflare Worker with D1, posting as a GitHub App (decided).** Free at this
   volume, nothing to patch, credential stays on the server. Adds TypeScript and
   a Cloudflare account.
2. **Dart service in a container.** Same language as the app, but an always-on
   machine to pay for and maintain.
3. **GitHub only, through an intake repository.** Free, but ships an extractable
   token in every binary; revoking it breaks reporting in installed versions.

Form layout: **one page (decided)** over a three-step flow, which adds taps and
makes earlier answers harder to fix.

## Two deliverables

- **Relay:** new public repository `submersion-app/report-relay` (TypeScript,
  Wrangler), deployed by its own GitHub Actions workflow.
- **App:** this repository, new feature folder `lib/features/problem_report/`.

The relay address is one constant in the app. While it is empty, both entry
points keep opening GitHub as today, so the app PR can merge before the relay is
live. Setting the address turns the feature on. (Call) The relay went live before
the app PR merged, so that PR sets the address itself.

## App

### Entry points

Settings > About "Report an issue" becomes "Report a problem"; the planning
disclaimer uses the same action. Both open `/report-problem`. If a draft exists,
the About row's subtitle says "Draft saved". A second About row, "My reports",
appears once a report has been sent, also when its answer was lost. The form's menu offers "Open GitHub instead".

### Form (one page)

| Field | Shown for | Rule |
|---|---|---|
| Bug / Change request | both | required, starts on Bug |
| Title | both | required, up to 120 characters |
| What happened / What would you like | both | required, up to 10,000 |
| Steps to reproduce, one row per step | bug | optional, up to 20 rows of 500 |
| What did you expect | bug | optional, up to 2,000 |
| GitHub username | both | optional, GitHub's username format |

Switching to Change request hides the bug fields but keeps their text in the
draft; hidden text is not sent. Fields carry hints based on the issue templates.

### Draft

One draft per device, saved shortly after each edit and when the page closes or
the app goes to the background. It is removed only by a confirmed Discard or a
successful send.

The draft, the report tokens and the installation ID live in their own
device-local store: a file on native platforms, browser storage on the web. They
are not in the dive database, not synced and not in the app's own backups. The
file is added to both Android backup exclusion lists, because ordinary
preferences are copied to a new phone there, and its folder is marked to stay out
of iCloud and Time Machine backups.

Two browser tabs share that store, so a tab saves only what it changed since it
last read or saved, never its whole copy. Reports sent or removed in the other
tab stay as they are; of two edits to the draft, the last one wins.

### Preview and send

The app builds the preview itself, so nothing leaves the device before the diver
agrees. The page shows:

1. What is public: the exact title and text, app version with build, platform, OS
   version and a short report reference. It says the text is published as a new
   issue, or as a comment if the diver picks an existing one.
2. What stays private: a random installation ID and a scrambled IP address, with
   a link to the privacy policy and a short note on minimum age.
3. An unticked "I agree to publish this report" box, required to send.

Send passes the report to the relay, which looks for similar open issues first:

- None found, or the search failed or was over its limit: published at once.
- Up to five found: nothing is published yet. The app lists them, each with
  "Open" and "This is my problem", plus "Send as a new report".

The report ID and token are saved before the report goes out. If that fails,
nothing is sent and the app says so: without them a lost answer could lead to a
second issue, and the diver could never follow or remove the report.

Offline or failed: a clear message, the draft stays, Retry and "Open GitHub
instead" are offered. A rate limit or a block gets its own message. If the result
of a send is unknown, the app asks the relay about that report before it allows
an edited version; if it was published, the app shows the link instead.

### After sending and My reports

The confirmation shows the issue link with Open and Copy. "My reports" lists
title, date, issue number and Open/Closed, newest first, stored on the device
with each report's token. Opening the list refreshes the status in one request;
offline it shows the last known status, and a report the relay no longer knows
counts as Closed. A report whose answer was lost comes first, as "Not
confirmed", until the relay knows it; nothing is sent to find out. While its
draft is still there, the entry opens the form. "Remove" (with confirmation)
deletes the entry and its token at once. It says the public issue stays, with
the contact address for removing its text, and that the relay keeps the link
between issue and installation for up to 30 more days to stop abuse.

### Version and OS

Reuse `LogEnvironment` and `formatAppVersion`. On the web `LogEnvironment` gives
the raw user agent, so a small parser reduces it to browser name and version.

All text is localised in the app's 12 languages. Relay errors arrive as codes and
the app supplies the wording. Issue headings are English; the user's text is
published as written.

## Relay

### API (JSON, versioned under `/v1`)

| Call | Purpose |
|---|---|
| `POST /v1/reports` | publish, or return similar issues and publish nothing |
| `POST /v1/reports/status` | state for a list of tokens (up to 100) |
| `POST /v1/reports/delete` | remove one report by token |
| `POST /v1/github/webhook` | signed GitHub events |

- A send carries the fields, a text format version, a hash of the previewed text,
  and the diver's choice once made: new report, or a comment on issue N.
- App and relay build the text by the same rules, held together by one shared set
  of test cases. The relay keeps older format versions so installed apps go on
  working, and refuses to publish text that differs from the preview.
- **No duplicates from retries.** The app creates a random report ID and secret
  token and keeps them in the draft. The relay records the report as pending
  before calling GitHub and stores only the token's hash. A repeated ID returns
  the first result. If GitHub's answer was lost, the relay looks through its
  recent issues and comments for the public report reference before posting again.
- Any origin may call it, so self-hosted web copies work; it uses no cookies.
- Errors: `invalid`, `rate_limited`, `blocked`, `text_mismatch`,
  `target_closed`, `github_unavailable`.

### GitHub

A GitHub App limited to Issues on `submersion-app/submersion`. New issues get type
Bug or Feature and the new label `reported-in-app`.

User text appears literally, with its line breaks: Markdown is not formatted,
links are readable but not clickable, and it cannot mention people, reference
issues, embed images or inject HTML. The preview shows the same plain text. The
one mention is the optional GitHub username; if no such account exists, the relay
returns `invalid` for that field and publishes nothing. (Call)

### Limits and blocking

- 5 published reports a day per installation and 10 per IP address, with a higher
  cap on requests overall. Configurable without an app release. (Call)
- IP addresses are stored only as a keyed hash and deleted after 24 hours.
- Adding the label `reporter-blocked` to an issue blocks the installation that
  opened it; removing the label unblocks it. A report added as a comment has no
  issue to label, so a maintainer script in the relay repository blocks by
  comment ID. (Call)

### Stored data and retention

Per report: report ID, token hash, installation ID hash, a hash of the published
text (so the app can tell which version is public), issue or comment number, time
and state. Never the text. Records are deleted 30 days after the issue
closes; reopening within that time cancels it. The app then shows the report as
Closed. An issue that was deleted or moved to another repository counts as
closed. A report that never reached GitHub is deleted 30 days after it was sent.
"Remove" deletes the token hash at once and the rest after 30
days at most, so sending abuse and tapping Remove does not avoid a block. (Call)

A block keeps the installation hash and the issue or comment number that caused
it, so it can still be lifted after the report record is gone.

GitHub does not resend failed webhooks by itself, so a daily job compares state
and labels with GitHub and runs the deletions.

This retention was first proposed for a later phase. It belongs here because the
installation ID is private data under the issue's own table. (Call)

## Privacy texts

`PRIVACY.md`, `TERMS.md` and `README.md` all say no Submersion server exists. The
app PR corrects them and adds a section on problem reports: what is sent, what is
public, what the relay keeps and for how long, Cloudflare and GitHub as providers
outside the EU, and how to have data removed. It is worded for versions that offer
the form, so it is true before and after the feature is switched on. The iOS and
macOS privacy manifests declare the newly collected data.

## Testing

- Relay: unit tests for validation, escaping, limits, idempotent sends, webhook
  signatures and retention, with GitHub mocked. One manual end-to-end run
  against a scratch repository before going live.
- App: draft persistence, both report kinds, preview, duplicate choice, every
  error code, status refresh and the empty-address fallback, at phone and desktop
  widths, with an empty and a long report.

## What the maintainer sets up

1. The public repository `submersion-app/report-relay`.
2. An API token for the Cloudflare account that already holds the
   `submersion.app` zone, stored as a secret there. The Worker's custom domain
   `report.submersion.app` is created in that account.
3. The GitHub App, installed on the app repository, with its webhook address.
4. Worker secrets: the App's key, the webhook secret and the IP hashing key.
5. Labels `reported-in-app` and `reporter-blocked`.
6. The App Store and Play privacy forms, before the feature is switched on.

## Left to the builder

File layout, state management within the app's Riverpod conventions, D1 schema,
exact wording, and how the preview page is composed.
