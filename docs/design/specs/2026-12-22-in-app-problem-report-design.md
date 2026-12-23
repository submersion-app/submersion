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
live. Setting the address turns the feature on. (Call)

## App

### Entry points

Settings > About "Report an issue" becomes "Report a problem"; the planning
disclaimer uses the same action. Both open `/report-problem`. If a draft exists,
the About row's subtitle says "Draft saved". A second About row, "My reports",
appears once a report has been sent. The form's menu offers "Open GitHub instead".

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
the app goes to the background. It lives in device-local preferences: not in the
dive database, not synced, not in backups. It is removed only by a confirmed
Discard or a successful send.

### Preview and send

Preview asks the relay to render the report and find similar issues. The app
shows the relay's rendered title and body, so the preview is the published text.
The page shows:

1. Up to five similar open issues, each with "Open" and "This is my problem".
   Choosing one switches the preview to a comment on that issue; it can be undone.
   If the search fails, the page says so and sending still works.
2. What is public: the rendered text, app version with build, platform, OS version.
3. What stays private: a random installation ID and a scrambled IP address, with
   a link to the privacy policy and a short note on minimum age.
4. An unticked "I agree to publish this report" box, required to send.

Any edit after the preview needs a new preview. Offline or failed: a clear
message, the draft stays, Retry and "Open GitHub instead" are offered. A rate
limit or a block gets its own message.

### After sending and My reports

The confirmation shows the issue link with Open and Copy. "My reports" lists
title, date, issue number and Open/Closed, newest first, stored on the device
with each report's token. Opening the list refreshes the status in one request;
offline it shows the last known status. "Remove" (with confirmation) deletes the
entry and the relay's record, and says the public issue stays, with the contact
address for removing its text.

### Version and OS

Reuse `LogEnvironment` and `formatAppVersion`. On the web the platform line holds
the browser and its version, not the raw user agent.

All text is localised in the app's 12 languages. Relay errors arrive as codes and
the app supplies the wording. Issue headings are English; the user's text is
published as written.

## Relay

### API (JSON, versioned under `/v1`)

| Call | Purpose |
|---|---|
| `POST /v1/reports/preview` | validate, render, return similar issues |
| `POST /v1/reports` | create an issue, or a comment on `targetIssue` |
| `POST /v1/reports/status` | state for a list of tokens (up to 100) |
| `POST /v1/reports/delete` | delete the record for one token |
| `POST /v1/github/webhook` | signed GitHub events |

- The app creates a random report ID and secret token before the first send and
  keeps them in the draft. The relay stores the token's hash. Sending the same
  report ID again returns the first result, so a retry never makes two issues.
- The send request carries a hash of the previewed text. If the relay would
  publish something different, it refuses and the app shows a new preview.
- Any origin may call it, so self-hosted web copies work; it uses no cookies.
- Errors: `invalid`, `rate_limited`, `blocked`, `preview_changed`,
  `target_closed`, `github_unavailable`.

### GitHub

A GitHub App limited to Issues on `submersion-app/submersion`. New issues get type
Bug or Feature and the new label `reported-in-app`. User text is escaped so it
cannot mention people, reference issues, embed images or inject HTML. The one
mention allowed is the optional GitHub username, if that account exists.

### Limits and blocking

- Per installation: 5 reports and 30 previews a day. Per IP address: 10 reports
  and 60 previews a day. Configurable without an app release. (Call)
- IP addresses are stored only as a keyed hash and deleted after 24 hours.
- Adding the label `reporter-blocked` to an issue blocks the installation that
  opened it; removing the label unblocks it. A report added as a comment has no
  issue to label, so a maintainer script in the relay repository blocks by
  comment ID. (Call)

### Stored data and retention

Per report: report ID, token hash, installation ID hash, issue or comment number,
time and state. Never the text. Records are deleted 30 days after the issue
closes; reopening within that time cancels it. The app then keeps showing the
last known status. Block entries hold only the installation hash and remain until
unblocked.

This retention was first proposed for a later phase. It belongs here because the
installation ID is private data under the issue's own table. (Call)

## Privacy policy

`PRIVACY.md` says no Submersion server exists. The app PR replaces those claims
with a section on problem reports: what is sent, what is public, what the relay
keeps and for how long, Cloudflare and GitHub as providers outside the EU, and
how to have data removed.

## Testing

- Relay: unit tests for validation, escaping, limits, idempotent sends, webhook
  signatures and retention, with GitHub mocked. One manual end-to-end run
  against a scratch repository before going live.
- App: draft persistence, both report kinds, preview, duplicate choice, every
  error code, status refresh and the empty-address fallback, at phone and desktop
  widths, with an empty and a long report.

## What the maintainer sets up

1. Cloudflare account and an API token stored as a secret in `report-relay`.
2. The GitHub App, installed on the repository, with its key as a Worker secret.
3. DNS for `report.submersion.app`.
4. Labels `reported-in-app` and `reporter-blocked`.

## Left to the builder

File layout, state management within the app's Riverpod conventions, D1 schema,
exact wording, and how the preview page is composed.
